import Foundation
import JavaScriptCore

/// Executes TachiAnime JS and Mangayomi JS extensions natively inside Apple's JavaScriptCore.
final class JSAnimeSource: UnifiedAnimeSource {
    let ext: InstalledJSExtension

    var id: String { ext.id }
    var name: String { ext.name }
    var lang: String { ext.lang }
    var version: String { ext.version }
    var description: String { ext.description }
    var baseUrl: String { ext.baseUrl }
    var iconUrl: String? { ext.iconUrl }
    var isInstalledExtension: Bool { true }
    var runtime: ExtensionRuntime { ext.runtime }

    private let queue: DispatchQueue
    private var context: JSContext?

    init(ext: InstalledJSExtension) {
        self.ext = ext
        self.queue = DispatchQueue(label: "com.tachianime.js.\(ext.id)", qos: .userInitiated)
    }

    private func ensureContext() throws -> JSContext {
        if let existing = context { return existing }
        guard let ctx = JSContext() else {
            throw NSError(domain: "JSExtensionHost", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to initialize JSContext"])
        }

        var lastException: String?
        ctx.exceptionHandler = { _, exc in
            lastException = exc?.toString() ?? "Unknown JavaScript error"
        }

        // Native HTTP bridge (shares HTTPCookieStorage.shared with WKWebView)
        let nativeFetch: @convention(block) (String, String, String, String) -> [String: Any] = { url, method, headersJson, body in
            var headers: [String: String] = [:]
            if let data = headersJson.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                for (k, v) in obj {
                    headers[k] = String(describing: v)
                }
            }
            let res = NetworkClient.shared.fetchSync(
                url: url,
                method: method.isEmpty ? "GET" : method,
                headers: headers,
                bodyString: body.isEmpty ? nil : body
            )
            return [
                "body": res.body,
                "statusCode": res.statusCode,
                "headers": res.headers,
                "url": res.finalUrl,
            ]
        }
        ctx.setObject(nativeFetch, forKeyedSubscript: "__nativeFetch" as NSString)

        let prefPrefix = "tachianime.jspref.\(ext.id)."
        let prefGet: @convention(block) (String) -> String = { key in
            UserDefaults.standard.string(forKey: prefPrefix + key) ?? ""
        }
        let prefSet: @convention(block) (String, String) -> Void = { key, val in
            UserDefaults.standard.set(val, forKey: prefPrefix + key)
        }
        ctx.setObject(prefGet, forKeyedSubscript: "__nativePrefGet" as NSString)
        ctx.setObject(prefSet, forKeyedSubscript: "__nativePrefSet" as NSString)

        let atobFn: @convention(block) (String) -> String = { b64 in
            guard let data = Data(base64Encoded: b64) else { return "" }
            return String(data: data, encoding: .utf8) ?? ""
        }
        let btoaFn: @convention(block) (String) -> String = { raw in
            Data(raw.utf8).base64EncodedString()
        }
        ctx.setObject(atobFn, forKeyedSubscript: "atob" as NSString)
        ctx.setObject(btoaFn, forKeyedSubscript: "btoa" as NSString)

        ctx.evaluateScript(Self.runtimeBootstrapJS)
        if let err = lastException {
            throw NSError(domain: "JSExtensionHost", code: 2, userInfo: [NSLocalizedDescriptionKey: "Runtime bootstrap error: \(err)"])
        }

        let manifestDict: [String: Any] = [
            "id": ext.id,
            "name": ext.name,
            "lang": ext.lang,
            "version": ext.version,
            "baseUrl": ext.baseUrl,
            "apiUrl": ext.apiUrl ?? "",
            "iconUrl": ext.iconUrl ?? "",
            "runtime": ext.runtime.rawValue,
        ]
        ctx.setObject(manifestDict, forKeyedSubscript: "__extManifest" as NSString)

        // Normalize ES module `export default` syntax so JavaScriptCore can evaluate scripts directly
        let normalizedCode = ext.cachedScript
            .replacingOccurrences(of: "export default function", with: "function __tachianimeDefaultExport")
            .replacingOccurrences(of: "export default ", with: "var __tachianimeDefaultExport = ")

        let wrapper: String
        if ext.runtime == .mangayomiJS {
            wrapper = """
            (function() {
                \(normalizedCode)
                if (typeof DefaultExtension !== 'undefined') {
                    globalThis.__activeSource = __wrapMangayomi(new DefaultExtension());
                } else if (typeof __tachianimeDefaultExport === 'function') {
                    globalThis.__activeSource = __tachianimeDefaultExport(__createContext(__extManifest));
                } else {
                    throw new Error('Mangayomi script did not define DefaultExtension');
                }
            })();
            """
        } else {
            wrapper = """
            (function() {
                \(normalizedCode)
                var ctx = __createContext(__extManifest);
                if (typeof __tachianimeDefaultExport === 'function') {
                    globalThis.__activeSource = __tachianimeDefaultExport(ctx);
                } else if (typeof createSource === 'function') {
                    globalThis.__activeSource = createSource(ctx);
                } else if (typeof __tachianimeDefaultExport === 'object' && __tachianimeDefaultExport) {
                    globalThis.__activeSource = __tachianimeDefaultExport;
                } else if (typeof DefaultExtension !== 'undefined') {
                    globalThis.__activeSource = __wrapMangayomi(new DefaultExtension());
                } else {
                    throw new Error('Extension must export default createSource(ctx) or class DefaultExtension');
                }
            })();
            """
        }

        ctx.evaluateScript(wrapper)
        if let err = lastException {
            throw NSError(domain: "JSExtensionHost", code: 3, userInfo: [NSLocalizedDescriptionKey: err])
        }

        self.context = ctx
        return ctx
    }

    private func invokeAsyncJSON(method: String, args: [Any]) async throws -> Any {
        try await withCheckedThrowingContinuation { cont in
            queue.async { [weak self] in
                guard let self else {
                    cont.resume(throwing: NSError(domain: "JSExtensionHost", code: -1, userInfo: [NSLocalizedDescriptionKey: "Source deallocated"]))
                    return
                }
                do {
                    let ctx = try self.ensureContext()
                    var settled = false
                    let finish: (Result<Any, Error>) -> Void = { result in
                        guard !settled else { return }
                        settled = true
                        switch result {
                        case .success(let val): cont.resume(returning: val)
                        case .failure(let err): cont.resume(throwing: err)
                        }
                    }

                    let onResolve: @convention(block) (String) -> Void = { jsonStr in
                        if let data = jsonStr.data(using: .utf8),
                           let parsed = try? JSONSerialization.jsonObject(with: data) {
                            finish(.success(parsed))
                        } else {
                            finish(.success(jsonStr))
                        }
                    }
                    let onReject: @convention(block) (String) -> Void = { errMsg in
                        finish(.failure(NSError(domain: "JSExtensionHost", code: 4, userInfo: [NSLocalizedDescriptionKey: errMsg])))
                    }

                    guard let runner = ctx.objectForKeyedSubscript("__invokeSourceMethod") else {
                        finish(.failure(NSError(domain: "JSExtensionHost", code: 5, userInfo: [NSLocalizedDescriptionKey: "Missing JS bridge runner"])))
                        return
                    }

                    let argsData = try JSONSerialization.data(withJSONObject: args)
                    let argsJson = String(data: argsData, encoding: .utf8) ?? "[]"
                    let jsResolve = JSValue(object: onResolve, in: ctx) as Any
                    let jsReject = JSValue(object: onReject, in: ctx) as Any
                    runner.call(withArguments: [
                        method,
                        argsJson,
                        jsResolve,
                        jsReject,
                    ])
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    func getPopular(page: Int) async throws -> PagedAnimeResult {
        let raw = try await invokeAsyncJSON(method: "getPopular", args: [page])
        return parsePagedResult(raw)
    }

    func getLatest(page: Int) async throws -> PagedAnimeResult {
        let raw = try await invokeAsyncJSON(method: "getLatest", args: [page])
        return parsePagedResult(raw)
    }

    func search(query: String, page: Int) async throws -> PagedAnimeResult {
        let raw = try await invokeAsyncJSON(method: "search", args: [query, page])
        return parsePagedResult(raw)
    }

    func getDetails(animeId: String) async throws -> AnimeDetail {
        let raw = try await invokeAsyncJSON(method: "getAnimeDetails", args: [animeId])
        guard let dict = raw as? [String: Any] else {
            return AnimeDetail(id: animeId, title: "Untitled", coverUrl: "")
        }
        let epsRaw = dict["episodes"] as? [[String: Any]] ?? []
        let episodes = epsRaw.enumerated().map { idx, ep in
            EpisodeItem(
                id: String(describing: ep["id"] ?? "\(animeId)-ep-\(idx + 1)"),
                number: (ep["number"] as? Int) ?? (idx + 1),
                title: (ep["title"] as? String) ?? "Episode \(idx + 1)",
                thumbnailUrl: ep["thumbnail"] as? String,
                duration: ep["duration"] as? String,
                aired: ep["aired"] as? String
            )
        }
        return AnimeDetail(
            id: String(describing: dict["id"] ?? animeId),
            title: (dict["title"] as? String) ?? "Untitled",
            coverUrl: (dict["cover"] as? String) ?? "",
            bannerUrl: dict["banner"] as? String,
            synopsis: (dict["synopsis"] as? String) ?? "No synopsis available.",
            genres: dict["genres"] as? [String] ?? [],
            studio: dict["studio"] as? String,
            rating: dict["rating"] as? String,
            year: dict["year"] as? String,
            status: dict["status"] as? String,
            episodes: episodes
        )
    }

    func getVideoStreams(episodeId: String, animeId: String) async throws -> [VideoStream] {
        let raw = try await invokeAsyncJSON(method: "getVideoSources", args: [episodeId, animeId])
        guard let dict = raw as? [String: Any] else { return [] }
        let sourcesArr = dict["sources"] as? [[String: Any]] ?? []
        let globalSubsArr = dict["subtitles"] as? [[String: Any]] ?? []
        let globalSubs = globalSubsArr.compactMap { s -> SubtitleItem? in
            guard let url = (s["url"] as? String) ?? (s["file"] as? String), !url.isEmpty else { return nil }
            return SubtitleItem(url: url, lang: (s["label"] as? String) ?? (s["lang"] as? String) ?? "Sub")
        }

        return sourcesArr.enumerated().compactMap { idx, src in
            guard let url = src["url"] as? String, !url.isEmpty else { return nil }
            let format = (src["format"] as? String)?.lowercased() ?? ""
            let isHls = format == "hls" || url.lowercased().contains(".m3u8")
            var headers: [String: String] = [:]
            if let h = src["headers"] as? [String: Any] {
                for (k, v) in h { headers[k] = String(describing: v) }
            }
            let perTrackSubs = (src["subtitles"] as? [[String: Any]] ?? []).compactMap { s -> SubtitleItem? in
                guard let u = (s["url"] as? String) ?? (s["file"] as? String), !u.isEmpty else { return nil }
                return SubtitleItem(url: u, lang: (s["label"] as? String) ?? (s["lang"] as? String) ?? "Sub")
            }
            let perTrackAudios = (src["audios"] as? [[String: Any]] ?? []).compactMap { a -> AudioTrackItem? in
                guard let u = (a["url"] as? String) ?? (a["file"] as? String), !u.isEmpty else { return nil }
                return AudioTrackItem(url: u, lang: (a["label"] as? String) ?? (a["lang"] as? String) ?? "Audio")
            }
            return VideoStream(
                url: url,
                quality: (src["quality"] as? String) ?? (isHls ? "Auto (HLS)" : "MP4"),
                server: (src["server"] as? String) ?? "Server \(idx + 1)",
                isHls: isHls,
                headers: headers,
                subtitles: perTrackSubs.isEmpty ? globalSubs : perTrackSubs,
                audioTracks: perTrackAudios
            )
        }
    }

    private func parsePagedResult(_ raw: Any) -> PagedAnimeResult {
        guard let dict = raw as? [String: Any] else {
            return PagedAnimeResult(items: [], hasNextPage: false)
        }
        let itemsArr = dict["items"] as? [[String: Any]] ?? []
        let items = itemsArr.enumerated().map { idx, item in
            AnimeItem(
                id: String(describing: item["id"] ?? idx),
                title: (item["title"] as? String) ?? "Untitled",
                coverUrl: (item["cover"] as? String) ?? "",
                bannerUrl: item["banner"] as? String,
                rating: item["rating"] as? String,
                year: item["year"] as? String,
                status: item["status"] as? String,
                episodeCount: item["episodeCount"] as? Int,
                subOrDub: item["subOrDub"] as? String
            )
        }
        return PagedAnimeResult(items: items, hasNextPage: (dict["hasNextPage"] as? Bool) ?? false)
    }

    /// Lightweight JS runtime providing fetch(), Client, MProvider, Document/Element HTML parser, SharedPreferences, and unpackJs.
    private static let runtimeBootstrapJS = """
    var globalThis = this;
    var console = { log: function(){}, warn: function(){}, error: function(){} };

    // Standard Mangayomi String.prototype helpers
    if (!String.prototype.substringBefore) {
        String.prototype.substringBefore = function(delim) {
            var i = this.indexOf(delim);
            return i === -1 ? String(this) : this.slice(0, i);
        };
    }
    if (!String.prototype.substringAfter) {
        String.prototype.substringAfter = function(delim) {
            var i = this.indexOf(delim);
            return i === -1 ? String(this) : this.slice(i + delim.length);
        };
    }
    if (!String.prototype.substringBeforeLast) {
        String.prototype.substringBeforeLast = function(delim) {
            var i = this.lastIndexOf(delim);
            return i === -1 ? String(this) : this.slice(0, i);
        };
    }
    if (!String.prototype.substringAfterLast) {
        String.prototype.substringAfterLast = function(delim) {
            var i = this.lastIndexOf(delim);
            return i === -1 ? String(this) : this.slice(i + delim.length);
        };
    }
    if (!String.prototype.substringBetween) {
        String.prototype.substringBetween = function(left, right) {
            var start = this.indexOf(left);
            if (start === -1) return '';
            start += left.length;
            var end = this.indexOf(right, start);
            return end === -1 ? '' : this.slice(start, end);
        };
    }

    function __fetchResponse(url, init) {
        init = init || {};
        var method = (init.method || 'GET').toUpperCase();
        var headers = init.headers || {};
        var body = '';
        if (init.body !== undefined && init.body !== null) {
            body = typeof init.body === 'string' ? init.body : JSON.stringify(init.body);
        }
        var raw = __nativeFetch(String(url), method, JSON.stringify(headers), body);
        var status = raw.statusCode || 0;
        var textBody = raw.body || '';
        return {
            ok: status >= 200 && status < 300,
            status: status,
            statusCode: status,
            url: raw.url || url,
            body: textBody,
            headers: raw.headers || {},
            text: function() { return Promise.resolve(textBody); },
            json: function() { return Promise.resolve(JSON.parse(textBody)); }
        };
    }

    function fetch(url, init) {
        try {
            return Promise.resolve(__fetchResponse(url, init));
        } catch (e) {
            return Promise.reject(e);
        }
    }

    // Minimal resilient HTML parser for Document.select / selectFirst / attr / text
    function __decodeEntities(str) {
        return String(str || '')
            .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
            .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, ' ');
    }

    function __parseAttributes(attrStr) {
        var attrs = {};
        var re = /([a-zA-Z0-9_:\\-]+)(?:\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s"'=<>`]+)))?/g;
        var m;
        while ((m = re.exec(attrStr || '')) !== null) {
            attrs[m[1].toLowerCase()] = __decodeEntities(m[2] !== undefined ? m[2] : (m[3] !== undefined ? m[3] : (m[4] || '')));
        }
        return attrs;
    }

    function __parseTree(html) {
        var root = { tag: '#document', attrs: {}, children: [], textParts: [], rawHtml: String(html || '') };
        var stack = [root];
        var voidTags = { area:1, base:1, br:1, col:1, embed:1, hr:1, img:1, input:1, link:1, meta:1, param:1, source:1, track:1, wbr:1 };
        var tokenRe = /<!--([\\s\\S]*?)-->|<(\\/)?([a-zA-Z][a-zA-Z0-9\\-]*)([^>]*)>|([^<]+)/g;
        var m;
        while ((m = tokenRe.exec(String(html || ''))) !== null) {
            if (m[1] !== undefined) continue;
            if (m[5] !== undefined) {
                var parent = stack[stack.length - 1];
                parent.textParts.push(__decodeEntities(m[5]));
            } else if (m[2]) {
                var closeTag = m[3].toLowerCase();
                for (var i = stack.length - 1; i >= 1; i--) {
                    if (stack[i].tag === closeTag) { stack.length = i; break; }
                }
            } else {
                var tag = m[3].toLowerCase();
                var attrStr = m[4] || '';
                var selfClosing = /\\/\\s*$/.test(attrStr) || !!voidTags[tag];
                var node = { tag: tag, attrs: __parseAttributes(attrStr), children: [], textParts: [] };
                stack[stack.length - 1].children.push(node);
                if (!selfClosing) stack.push(node);
            }
        }
        return root;
    }

    function __nodeText(node) {
        if (!node) return '';
        var out = (node.textParts || []).join(' ');
        var kids = node.children || [];
        for (var i = 0; i < kids.length; i++) {
            out += ' ' + __nodeText(kids[i]);
        }
        return out.replace(/\\s+/g, ' ').trim();
    }

    function __matchSimple(node, sel) {
        if (!node || !node.tag || node.tag === '#document') return false;
        sel = sel.trim();
        if (!sel || sel === '*') return true;
        var tagMatch = sel.match(/^[a-zA-Z0-9\\-]+/);
        if (tagMatch && node.tag !== tagMatch[0].toLowerCase()) return false;
        var idMatches = sel.match(/#[a-zA-Z0-9_\\-]+/g) || [];
        for (var i = 0; i < idMatches.length; i++) {
            if ((node.attrs.id || '') !== idMatches[i].slice(1)) return false;
        }
        var clsMatches = sel.match(/\\.[a-zA-Z0-9_\\-]+/g) || [];
        if (clsMatches.length) {
            var classes = (node.attrs['class'] || '').split(/\\s+/);
            for (var j = 0; j < clsMatches.length; j++) {
                if (classes.indexOf(clsMatches[j].slice(1)) === -1) return false;
            }
        }
        var attrRe = /\\[([a-zA-Z0-9_\\-]+)(?:([*^$]?)=["']?([^"'\\]]+)["']?)?\\]/g;
        var am;
        while ((am = attrRe.exec(sel)) !== null) {
            var val = node.attrs[am[1].toLowerCase()];
            if (val === undefined) return false;
            if (am[3] !== undefined) {
                var op = am[2] || '';
                if (op === '' && val !== am[3]) return false;
                if (op === '*' && val.indexOf(am[3]) === -1) return false;
                if (op === '^' && val.indexOf(am[3]) !== 0) return false;
                if (op === '$' && val.slice(-am[3].length) !== am[3]) return false;
            }
        }
        return true;
    }

    function __queryNodes(rootNode, selector) {
        var groups = String(selector || '').split(',');
        var results = [];
        for (var g = 0; g < groups.length; g++) {
            var parts = groups[g].trim().replace(/\\s*>\\s*/g, ' ').split(/\\s+/).filter(Boolean);
            if (!parts.length) continue;
            var current = [rootNode];
            for (var p = 0; p < parts.length; p++) {
                var part = parts[p];
                var next = [];
                for (var c = 0; c < current.length; c++) {
                    var walk = function(n) {
                        var kids = n.children || [];
                        for (var k = 0; k < kids.length; k++) {
                            if (__matchSimple(kids[k], part)) next.push(kids[k]);
                            walk(kids[k]);
                        }
                    };
                    walk(current[c]);
                }
                current = next;
            }
            for (var r = 0; r < current.length; r++) {
                if (results.indexOf(current[r]) === -1) results.push(current[r]);
            }
        }
        return results;
    }

    function MElement(node) {
        this._node = node || null;
    }
    Object.defineProperties(MElement.prototype, {
        text: { get: function() { return __nodeText(this._node); } },
        className: { get: function() { return this.attr('class'); } },
        id: { get: function() { return this.attr('id'); } },
        getHref: { get: function() { return this.attr('href'); } },
        getSrc: { get: function() { return this.attr('src') || this.attr('data-src') || this.attr('data-lazy-src'); } },
        children: { get: function() { return (this._node ? this._node.children : []).map(function(c){ return new MElement(c); }); } }
    });
    MElement.prototype.attr = function(name) {
        if (!this._node || !this._node.attrs) return '';
        return this._node.attrs[String(name).toLowerCase()] || '';
    };
    MElement.prototype.hasAttr = function(name) {
        return !!(this._node && this._node.attrs && Object.prototype.hasOwnProperty.call(this._node.attrs, String(name).toLowerCase()));
    };
    MElement.prototype.select = function(sel) {
        if (!this._node) return [];
        return __queryNodes(this._node, sel).map(function(n){ return new MElement(n); });
    };
    MElement.prototype.selectFirst = function(sel) {
        var all = this.select(sel);
        return all.length ? all[0] : new MElement(null);
    };

    function Document(html) {
        this._root = __parseTree(html);
        this.html = String(html || '');
    }
    Object.defineProperty(Document.prototype, 'text', { get: function() { return __nodeText(this._root); } });
    Document.prototype.select = function(sel) {
        return __queryNodes(this._root, sel).map(function(n){ return new MElement(n); });
    };
    Document.prototype.selectFirst = function(sel) {
        var all = this.select(sel);
        return all.length ? all[0] : new MElement(null);
    };
    Document.prototype.querySelectorAll = Document.prototype.select;
    Document.prototype.querySelector = Document.prototype.selectFirst;

    function parseHtml(html) { return new Document(html); }

    function Client() {}
    Client.prototype.get = function(url, headers) { return fetch(url, { method: 'GET', headers: headers || {} }); };
    Client.prototype.post = function(url, headers, body) { return fetch(url, { method: 'POST', headers: headers || {}, body: body }); };
    Client.prototype.put = function(url, headers, body) { return fetch(url, { method: 'PUT', headers: headers || {}, body: body }); };
    Client.prototype.delete = function(url, headers, body) { return fetch(url, { method: 'DELETE', headers: headers || {}, body: body }); };

    function SharedPreferences() {}
    SharedPreferences.prototype.get = function(k) {
        var saved = __nativePrefGet(String(k));
        if (saved !== '') return saved;
        try {
            var inst = globalThis.__rawMangayomiInstance;
            if (inst && typeof inst.getSourcePreferences === 'function') {
                var prefs = inst.getSourcePreferences() || [];
                for (var i = 0; i < prefs.length; i++) {
                    var p = prefs[i];
                    if (p && p.key === k) {
                        if (p.editTextPreference && p.editTextPreference.value !== undefined) return p.editTextPreference.value;
                        if (p.listPreference && Array.isArray(p.listPreference.entryValues)) {
                            var idx = p.listPreference.valueIndex || 0;
                            return p.listPreference.entryValues[idx] || '';
                        }
                        if (p.switchPreferenceCompat && p.switchPreferenceCompat.value !== undefined) return p.switchPreferenceCompat.value;
                        if (p.multiSelectListPreference && Array.isArray(p.multiSelectListPreference.values)) return p.multiSelectListPreference.values;
                    }
                }
            }
        } catch (_) {}
        return '';
    };
    SharedPreferences.prototype.set = function(k, v) { __nativePrefSet(String(k), String(v)); };

    function MProvider() {
        this.source = __extManifest || {};
    }
    Object.defineProperty(MProvider.prototype, 'baseUrl', { get: function() { return (this.source && this.source.baseUrl) || ''; } });
    MProvider.prototype.getHeaders = function() { return {}; };
    MProvider.prototype.getSupportsLatest = function() { return true; };
    MProvider.prototype.getSourcePreferences = function() { return []; };
    MProvider.prototype.getFilterList = function() { return []; };

    function unpackJs(packed) {
        var match = String(packed || '').match(/eval\\(function\\(p,a,c,k,e,[dr]\\)\\{[\\s\\S]*?\\}\\('([\\s\\S]*?)',\\s*(\\d+),\\s*(\\d+),\\s*'([\\s\\S]*?)'\\.split\\('\\|'\\)/);
        if (!match) return packed;
        var p = match[1], a = parseInt(match[2], 10), c = parseInt(match[3], 10), k = match[4].split('|');
        var e = function(n) { return (n < a ? '' : e(Math.floor(n / a))) + ((n = n % a) > 35 ? String.fromCharCode(n + 29) : n.toString(36)); };
        while (c--) { if (k[c]) p = p.replace(new RegExp('\\\\b' + e(c) + '\\\\b', 'g'), k[c]); }
        return p;
    }

    function __createContext(manifest) {
        return {
            manifest: manifest,
            fetch: fetch,
            fetchJson: function(url, init) {
                return fetch(url, init).then(function(r) {
                    if (!r.ok) throw new Error('HTTP ' + r.status + ' from ' + url);
                    return r.json();
                });
            },
            fetchText: function(url, init) {
                return fetch(url, init).then(function(r) {
                    if (!r.ok) throw new Error('HTTP ' + r.status + ' from ' + url);
                    return r.text();
                });
            },
            parseHtml: parseHtml
        };
    }

    function __mapMangayomiList(res) {
        var list = (res && Array.isArray(res.list)) ? res.list : [];
        return {
            items: list.map(function(item, idx) {
                return {
                    id: String(item.link || item.url || item.id || idx),
                    title: String(item.name || item.title || 'Untitled'),
                    cover: String(item.imageUrl || item.cover || ''),
                    subOrDub: 'SUB'
                };
            }),
            hasNextPage: !!(res && res.hasNextPage)
        };
    }

    function __wrapMangayomi(inst) {
        globalThis.__rawMangayomiInstance = inst;
        return {
            getPopular: function(page) {
                return Promise.resolve(inst.getPopular(page || 1)).then(__mapMangayomiList);
            },
            getLatest: function(page) {
                var fn = inst.getLatestUpdates || inst.getLatest || inst.getPopular;
                return Promise.resolve(fn.call(inst, page || 1)).then(__mapMangayomiList);
            },
            search: function(query, page) {
                return Promise.resolve(inst.search(query, page || 1, [])).then(__mapMangayomiList);
            },
            getAnimeDetails: function(animeId) {
                return Promise.resolve(inst.getDetail(animeId)).then(function(d) {
                    var eps = (d && (d.chapters || d.episodes)) || [];
                    return {
                        id: animeId,
                        title: String((d && (d.name || d.title)) || 'Untitled'),
                        cover: String((d && (d.imageUrl || d.cover)) || ''),
                        synopsis: String((d && d.description) || 'No synopsis available.'),
                        genres: (d && Array.isArray(d.genre)) ? d.genre.map(String) : [],
                        studio: d && d.author ? String(d.author) : undefined,
                        episodes: eps.map(function(ep, idx) {
                            return {
                                id: String(ep.url || ep.link || ep.id || (animeId + '-ep-' + (idx + 1))),
                                number: idx + 1,
                                title: String(ep.name || ep.title || ('Episode ' + (idx + 1)))
                            };
                        })
                    };
                });
            },
            getVideoSources: function(episodeId) {
                return Promise.resolve(inst.getVideoList(episodeId)).then(function(list) {
                    var arr = Array.isArray(list) ? list : [];
                    var sources = [];
                    var subtitles = [];
                    for (var i = 0; i < arr.length; i++) {
                        var v = arr[i];
                        var url = String(v.url || v.originalUrl || '');
                        if (!url) continue;
                        var isHls = url.toLowerCase().indexOf('.m3u8') !== -1;
                        var trackSubs = [];
                        var rawSubs = v.subtitles || v.subtitleTracks || [];
                        if (Array.isArray(rawSubs)) {
                            for (var s = 0; s < rawSubs.length; s++) {
                                var subUrl = rawSubs[s].file || rawSubs[s].url;
                                if (subUrl) {
                                    var subObj = { url: String(subUrl), label: String(rawSubs[s].label || rawSubs[s].lang || 'Sub') };
                                    trackSubs.push(subObj);
                                    subtitles.push(subObj);
                                }
                            }
                        }
                        var trackAudios = [];
                        var rawAudios = v.audios || v.audioTracks || [];
                        if (Array.isArray(rawAudios)) {
                            for (var a = 0; a < rawAudios.length; a++) {
                                var audUrl = rawAudios[a].file || rawAudios[a].url;
                                if (audUrl) {
                                    trackAudios.push({ url: String(audUrl), label: String(rawAudios[a].label || rawAudios[a].lang || 'Audio') });
                                }
                            }
                        }
                        sources.push({
                            url: url,
                            quality: String(v.quality || (isHls ? 'Auto (HLS)' : 'MP4')),
                            format: isHls ? 'hls' : 'mp4',
                            server: String(v.quality || ('Server ' + (i + 1))),
                            headers: v.headers || {},
                            subtitles: trackSubs,
                            audios: trackAudios
                        });
                    }
                    return { sources: sources, subtitles: subtitles };
                });
            }
        };
    }

    function __invokeSourceMethod(methodName, argsJson, onResolve, onReject) {
        try {
            var src = globalThis.__activeSource;
            if (!src || typeof src[methodName] !== 'function') {
                onReject('Source does not implement ' + methodName + '()');
                return;
            }
            var args = JSON.parse(argsJson || '[]');
            Promise.resolve(src[methodName].apply(src, args))
                .then(function(res) { onResolve(JSON.stringify(res || {})); })
                .catch(function(err) { onReject(String((err && err.message) || err || 'JS error')); });
        } catch (err) {
            onReject(String((err && err.message) || err || 'JS error'));
        }
    }
    """
}
