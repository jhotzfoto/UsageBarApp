// UsageBarApp helper for your other Macs (MacBook Air, iMac).
//
// Reads this Mac's Claude Code transcripts (~/.claude/projects) and writes a small summary of its
// recent activity (session titles, project folders, message times, token counts and model names; never
// any message text) to <outputDir>/<this Mac's name>.json, which iCloud Drive carries to the main Mac.
// UsageBarApp there merges it into Top chats. Same parsing as UsageBarApp's own (ChatTracking.updateCode).
//
// Run: /usr/bin/osascript -l JavaScript claude-activity-helper.js <outputDir> [<stateDir>]
// install-helper.sh sets it up to run every 10 minutes.
ObjC.import('Foundation');

const KEEP_DAYS = 8;

function list(dir) {
    const items = $.NSFileManager.defaultManager.contentsOfDirectoryAtPathError($(dir), null);
    return items.isNil() ? [] : ObjC.deepUnwrap(items);
}

function readText(path) {
    const s = $.NSString.stringWithContentsOfFileEncodingError($(path), $.NSUTF8StringEncoding, null);
    return s.isNil() ? null : ObjC.unwrap(s);
}

function writeText(path, text) {
    return $(text).writeToFileAtomicallyEncodingError($(path), true, $.NSUTF8StringEncoding, null);
}

function usageTokens(u) {
    const its = Array.isArray(u.iterations) && u.iterations.length ? u.iterations : [u];
    let n = 0;
    for (const i of its) {
        for (const k of ['input_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens', 'output_tokens']) {
            n += Number(i[k] || 0);
        }
    }
    return n;
}

function run(argv) {
    const fm = $.NSFileManager.defaultManager;
    const home = ObjC.unwrap($.NSHomeDirectory());
    const outDir = argv[0];
    if (!outDir) throw new Error('usage: claude-activity-helper.js <outputDir> [<stateDir>]');
    const stateDir = argv[1] || home + '/Library/Application Support/UsageBarApp-helper';
    const root = home + '/.claude/projects';
    const now = Date.now() / 1000;
    const cutoff = now - KEEP_DAYS * 86400;
    fm.createDirectoryAtPathWithIntermediateDirectoriesAttributesError($(stateDir), true, $(), null);
    fm.createDirectoryAtPathWithIntermediateDirectoriesAttributesError($(outDir), true, $(), null);

    const statePath = stateDir + '/state.json';
    let st = { offsets: {}, sessions: {} };
    const saved = readText(statePath);
    if (saved) { try { st = JSON.parse(saved); } catch (e) { /* start over */ } }

    const paths = [];
    for (const p of list(root)) {
        const pd = root + '/' + p;
        for (const f of list(pd)) {
            if (f.endsWith('.jsonl')) paths.push([pd + '/' + f, false]);
            const sub = pd + '/' + f + '/subagents';
            for (const s of list(sub)) if (s.endsWith('.jsonl')) paths.push([sub + '/' + s, true]);
        }
    }

    const seenPaths = {};
    for (const [path, isSub] of paths) {
        seenPaths[path] = true;
        const attrs = fm.attributesOfItemAtPathError($(path), null);
        if (attrs.isNil()) continue;
        const size = Number(attrs.fileSize);
        const mtime = attrs.fileModificationDate.timeIntervalSince1970;
        if (mtime < cutoff) continue;
        const born = attrs.fileCreationDate.isNil() ? mtime : attrs.fileCreationDate.timeIntervalSince1970;
        let offset = st.offsets[path] || 0;
        if (size < offset) offset = 0;
        if (size <= offset) continue;
        const h = $.NSFileHandle.fileHandleForReadingAtPath($(path));
        if (h.isNil()) continue;
        h.seekToFileOffset(offset);
        const data = h.readDataToEndOfFile;
        h.closeFile;
        const text = ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding)) || '';
        const end = text.lastIndexOf('\n');
        if (end < 0) continue;                       // leave a half-written last line for next time
        const chunk = text.slice(0, end + 1);
        for (const line of chunk.split('\n')) {
            if (line.length <= 10) continue;
            if (line.indexOf('"assistant"') < 0 && line.indexOf('"ai-title"') < 0 && line.indexOf('"cwd"') < 0) continue;
            let d;
            try { d = JSON.parse(line); } catch (e) { continue; }
            const sid = d.sessionId;
            if (typeof sid !== 'string') continue;
            const cs = st.sessions[sid] || { events: {}, models: {} };
            if (!isSub) cs.created = Math.min(cs.created || born, born);
            if (!cs.project && typeof d.cwd === 'string') cs.project = d.cwd;
            if (d.type === 'ai-title' && d.aiTitle) cs.title = d.aiTitle;
            const m = d.message;
            if (d.type === 'assistant' && m && m.usage) {
                const ts = Date.parse(d.timestamp) / 1000;
                if (ts >= cutoff) {
                    const key = m.id || d.uuid || (sid + ':' + ts);
                    const n = usageTokens(m.usage);
                    if (!cs.events[key] || n > cs.events[key][1]) cs.events[key] = [ts, n];
                    if (typeof m.model === 'string' && m.model.indexOf('claude') === 0) cs.models[key] = m.model;
                }
            }
            st.sessions[sid] = cs;
        }
        st.offsets[path] = offset + Number($(chunk).lengthOfBytesUsingEncoding($.NSUTF8StringEncoding));
    }

    // Keep the last KEEP_DAYS days only.
    for (const p of Object.keys(st.offsets)) if (!seenPaths[p]) delete st.offsets[p];
    for (const sid of Object.keys(st.sessions)) {
        const cs = st.sessions[sid];
        for (const k of Object.keys(cs.events)) if (cs.events[k][0] < cutoff) { delete cs.events[k]; delete cs.models[k]; }
        if (!Object.keys(cs.events).length) delete st.sessions[sid];
    }
    writeText(statePath, JSON.stringify(st));

    let device = '';
    try {
        const app = Application.currentApplication();
        app.includeStandardAdditions = true;
        device = app.doShellScript('/usr/sbin/scutil --get ComputerName');
    } catch (e) { device = ObjC.unwrap($.NSProcessInfo.processInfo.hostName).replace(/\.local$/, ''); }
    device = device || 'Other Mac';
    const file = device.replace(/[^A-Za-z0-9 ._-]/g, '_') + '.json';
    writeText(outDir + '/' + file, JSON.stringify({ device: device, updated: now, sessions: st.sessions }));
    return 'Wrote ' + Object.keys(st.sessions).length + ' sessions to ' + file;
}
