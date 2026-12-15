//
//  DirectorServer.swift
//  Textream
//
//  Created by Fatih Kadir Akın on 8.02.2026.
//

import Foundation
import Network

// MARK: - Director State (App → Web)

struct DirectorState: Codable {
    var sourceText: String?
    var markers: [TextMarker]?
    var readUTF16: Int?
    var readingCPM: Int?
    var remainingSeconds: Int?
    let words: [String]
    let highlightedCharCount: Int
    let totalCharCount: Int
    let isActive: Bool
    let isDone: Bool
    let isListening: Bool
    let fontColor: String
    let cueColor: String
    let lastSpokenText: String
    let audioLevels: [Double]
}

// MARK: - Director Command (Web → App)

struct DirectorCommand: Codable {
    var markers: [TextMarker]?
    let type: String          // "setText", "updateText", "stop"
    let text: String?
    let readCharCount: Int?
}

// MARK: - Director Server

class DirectorServer {
    private var httpListener: NWListener?
    private var wsListener: NWListener?
    private var wsConnections: [NWConnection] = []
    private var authenticatedConnections: Set<ObjectIdentifier> = []
    private var broadcastTimer: Timer?

    // Connection limit to prevent resource exhaustion (CWE-400)
    private let maxConnections = 5

    // Dedicated queue for broadcasting to avoid blocking the main/UI thread
    private let broadcastQueue = DispatchQueue(label: "com.textream.director.broadcast")
    // Security: shared secret token for WebSocket authentication
    private var authToken: String = ""

    // Content state
    private var timeline = ReadingTimeline("")
    private var words: [String] = []
    private var totalCharCount: Int = 0
    private weak var speechRecognizer: SpeechRecognizer?
    private var contentActive: Bool = false
    private var lastBroadcastState: Data?

    private(set) var sourceText = ""
    private(set) var markers: [TextMarker] = []
    private var boundaries = [0]

    func setSource(_ source: String, markers: [TextMarker]) {
        self.sourceText = source
        self.markers = markers
        // Recognition counts graphemes in joined words. DOM ranges use raw UTF-16.
        boundaries = [0]
        var cursor = source.startIndex
        for (id, word) in splitTextIntoWords(source).enumerated() {
            guard let match = source.range(of: word, options: .literal, range: cursor..<source.endIndex) else { break }
            var offset = match.lowerBound.utf16Offset(in: source)
            if id > 0 { boundaries.append(offset) }
            for character in word {
                offset += character.utf16.count
                boundaries.append(offset)
            }
            cursor = match.upperBound
        }
    }

    func boundary(_ count: Int) -> Int {
        boundaries[min(max(0, count), boundaries.count - 1)]
    }

    func editedMarkers(text: String, incoming: [TextMarker]?, locked: Int) -> [TextMarker]? {
        let end = boundary(locked)
        let prefix = NSRange(location: 0, length: end)
        guard let range = Range(prefix, in: text), let original = Range(prefix, in: sourceText),
              text[range] == sourceText[original] else { return nil }
        let suffix = NSRange(location: end, length: text.utf16.count - end)
        let updated = incoming?.validated(in: text) ?? markers.editing(from: sourceText, to: text)
        return markers.compactMap { $0.clipped(to: prefix) } + updated.compactMap { $0.clipped(to: suffix) }
    }

    // Callbacks
    var onSetText: ((String, [TextMarker]) -> Void)?
    var onUpdateText: ((String, Int, [TextMarker]?) -> Void)?
    var onStop: (() -> Void)?

    var httpPort: UInt16 { NotchSettings.shared.directorServerPort }
    var wsPort: UInt16 { httpPort + 1 }
    var isRunning: Bool { httpListener != nil }
    var connectedClients: Int { wsConnections.count }

    // MARK: - Lifecycle

    func start() {
        stop()
        authToken = Self.generateToken()
        startHTTPListener()
        startWSListener()
    }

    func stop() {
        broadcastTimer?.invalidate()
        broadcastTimer = nil

        httpListener?.cancel()
        httpListener = nil
        wsListener?.cancel()
        wsListener = nil

        for conn in wsConnections { conn.cancel() }
        wsConnections.removeAll()
        authenticatedConnections.removeAll()
        contentActive = false
    }

    // MARK: - Content Management

    func showContent(speechRecognizer: SpeechRecognizer, words: [String], totalCharCount: Int) {
        self.speechRecognizer = speechRecognizer
        self.words = words
        timeline = ReadingTimeline(words.joined(separator: " "))
        self.totalCharCount = totalCharCount
        self.contentActive = true
        startBroadcasting()
    }

    func updateContent(words: [String], totalCharCount: Int) {
        self.words = words
        timeline = ReadingTimeline(words.joined(separator: " "))
        self.totalCharCount = totalCharCount
    }

    func hideContent() {
        contentActive = false
        broadcastTimer?.invalidate()
        broadcastTimer = nil
        broadcastInactive()
    }

    // MARK: - HTTP Server

    private func startHTTPListener() {
        guard let port = NWEndpoint.Port(rawValue: httpPort) else { return }
        do {
            httpListener = try NWListener(using: .tcp, on: port)
        } catch { return }

        httpListener?.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.httpListener = nil }
        }
        httpListener?.newConnectionHandler = { [weak self] conn in
            self?.handleHTTPConnection(conn)
        }
        httpListener?.start(queue: .main)
    }

    private func handleHTTPConnection(_ conn: NWConnection) {
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self else { conn.cancel(); return }
            guard error == nil else { conn.cancel(); return }

            let response = self.buildHTTPResponse()
            conn.send(content: response, completion: .contentProcessed { _ in
                conn.cancel()
            })
        }
    }

    private func buildHTTPResponse() -> Data {
        let html = Self.generateHTML(wsPort: wsPort, authToken: authToken)
        let body = Data(html.utf8)
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        return Data(header.utf8) + body
    }

    // MARK: - WebSocket Server

    private func startWSListener() {
        guard let port = NWEndpoint.Port(rawValue: wsPort) else { return }
        let params = NWParameters.tcp
        let wsOptions = NWProtocolWebSocket.Options()
        params.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

        do {
            wsListener = try NWListener(using: params, on: port)
        } catch { return }

        wsListener?.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.wsListener = nil }
        }
        wsListener?.newConnectionHandler = { [weak self] conn in
            self?.handleWSConnection(conn)
        }
        wsListener?.start(queue: .main)
    }

    private func handleWSConnection(_ conn: NWConnection) {
        guard wsConnections.count < maxConnections else {
            conn.cancel()
            return
        }
        conn.start(queue: .main)
        wsConnections.append(conn)
        receiveWSMessage(conn)

        // Auto-disconnect unauthenticated connections after 5 seconds
        let connId = ObjectIdentifier(conn)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self else { return }
            if !self.authenticatedConnections.contains(connId) {
                conn.cancel()
            }
        }

        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.wsConnections.removeAll { $0 === conn }
                self?.authenticatedConnections.remove(ObjectIdentifier(conn))
            default: break
            }
        }
    }

    private func receiveWSMessage(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, _, error in
            if error != nil { conn.cancel(); return }
            if let data {
                self?.handleIncomingMessage(data, from: conn)
            }
            self?.receiveWSMessage(conn)
        }
    }

    private func handleIncomingMessage(_ data: Data, from conn: NWConnection) {
        guard let command = try? JSONDecoder().decode(DirectorCommand.self, from: data) else { return }
        let connId = ObjectIdentifier(conn)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            // First message must be authentication
            if !self.authenticatedConnections.contains(connId) {
                if command.type == "auth", command.text == self.authToken {
                    self.authenticatedConnections.insert(connId)
                    self.lastBroadcastState = nil
                } else {
                    conn.cancel()
                }
                return
            }

            switch command.type {
            case "setText":
                if let text = command.text {
                    self.onSetText?(text, command.markers ?? [])
                }
            case "updateText":
                if let text = command.text, let readCharCount = command.readCharCount {
                    self.onUpdateText?(text, readCharCount, command.markers)
                    self.lastBroadcastState = nil
                }
            case "stop":
                self.onStop?()
            default:
                break
            }
        }
    }

    // MARK: - Token Generation

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Broadcasting

    private func startBroadcasting() {
        broadcastTimer?.invalidate()
        broadcastTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.broadcastCurrentState()
        }
    }

    private func broadcastCurrentState() {
        guard contentActive, !wsConnections.isEmpty else { return }

        broadcast(currentState())
    }

    func currentState() -> DirectorState {
        let mode = NotchSettings.shared.listeningMode
        let snapshot = RemotePace(recognizer: speechRecognizer, timeline: timeline, mode: mode,
                                  pace: NotchSettings.shared.readingPace)
        let charCount = snapshot.offset
        let effective = min(charCount, totalCharCount)
        let isDone = totalCharCount > 0 && effective >= totalCharCount

        return DirectorState(
            sourceText: sourceText,
            markers: markers,
            readUTF16: boundary(effective),
            readingCPM: snapshot.cpm, remainingSeconds: snapshot.remainingSeconds,
            words: words,
            highlightedCharCount: effective,
            totalCharCount: totalCharCount,
            isActive: true,
            isDone: isDone,
            isListening: speechRecognizer?.isListening ?? false,
            fontColor: NotchSettings.shared.fontColorPreset.cssColor,
            cueColor: NotchSettings.shared.cueColorPreset.cssColor,
            lastSpokenText: speechRecognizer?.lastSpokenText ?? "",
            audioLevels: (speechRecognizer?.audioLevels ?? []).map { Double($0) }
        )
    }

    private func broadcastInactive() {
        let state = DirectorState(
            words: [], highlightedCharCount: 0, totalCharCount: 0,
            isActive: false, isDone: false, isListening: false,
            fontColor: "#ffffff", cueColor: "#ffffff", lastSpokenText: "",
            audioLevels: []
        )
        broadcast(state)
    }

    private func broadcast(_ state: DirectorState) {
        guard !wsConnections.isEmpty, let data = try? JSONEncoder().encode(state) else { return }

        // Skip broadcast if state hasn't changed
        if let last = lastBroadcastState, last == data { return }
        lastBroadcastState = data

        let connections = wsConnections.filter { authenticatedConnections.contains(ObjectIdentifier($0)) }
        guard !connections.isEmpty else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "ws", metadata: [meta])

        broadcastQueue.async {
            for conn in connections {
                conn.send(content: data, contentContext: ctx, completion: .idempotent)
            }
        }
    }

    // MARK: - HTML Template

    static func generateHTML(wsPort: UInt16, authToken: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
        <title>Textream Director</title>
        <style>
        *{margin:0;padding:0;box-sizing:border-box}
        html,body{height:100%;overflow:hidden;background:#0a0a0a;color:#fff;
          font-family:-apple-system,BlinkMacSystemFont,'SF Pro Display','Helvetica Neue',system-ui,sans-serif}
        body{display:flex;flex-direction:column}

        /* Status bar */
        #status-bar{flex-shrink:0;padding:12px 20px;display:flex;align-items:center;gap:12px;
          border-bottom:1px solid rgba(255,255,255,0.08);background:rgba(0,0,0,0.4)}
        #status-dot{width:8px;height:8px;border-radius:50%;background:#ef4444;flex-shrink:0}
        #status-dot.connected{background:#22c55e}
        #status-dot.active{background:#facc15;animation:pulse-dot 1.5s ease-in-out infinite}
        @keyframes pulse-dot{0%,100%{opacity:1}50%{opacity:0.4}}
        #status-text{font-size:13px;color:rgba(255,255,255,0.5);flex:1}
        #progress-text{font-size:13px;font-weight:600;color:rgba(255,255,255,0.4);
          font-variant-numeric:tabular-nums}

        #palette{display:flex;gap:6px;padding:6px 12px;flex-wrap:wrap}
        #palette button{border:1px solid #ffffff44;color:white;border-radius:9px;min-width:30px;
          height:32px;background:#292933;font-size:17px;cursor:pointer}
        #palette button:focus-visible{outline:2px solid white}
        /* Editor area */
        #editor-wrap{flex:1;overflow:hidden;position:relative}
        #editor-container{height:100%;overflow-y:auto;padding:20px;
          -webkit-overflow-scrolling:touch}
        #editor-container::-webkit-scrollbar{display:none}

        /* Read portion (locked) */
        #read-text{color:rgba(255,255,255,0.35);font-size:18px;line-height:1.7;
          font-weight:500;white-space:pre-wrap;word-wrap:break-word;
          pointer-events:none;user-select:none}
        #read-text:empty{display:none}

        /* Editable portion */
        #edit-text{color:#fff;font-size:18px;line-height:1.7;font-weight:500;
          white-space:pre-wrap;word-wrap:break-word;outline:none;
          min-height:60vh;caret-color:#facc15}
        #edit-text:empty::before{content:attr(data-placeholder);color:rgba(255,255,255,0.2)}

        /* Divider between read and edit */
        #read-divider{height:2px;background:linear-gradient(to right,#facc15,transparent);
          margin:8px 0;border-radius:1px;display:none}
        #read-divider.visible{display:block}

        /* Bottom controls */
        #controls{flex-shrink:0;padding:16px 20px;
          border-top:1px solid rgba(255,255,255,0.08);
          display:flex;align-items:center;gap:12px;background:rgba(0,0,0,0.4)}
        .ctrl-btn{border:none;border-radius:12px;padding:12px 28px;font-size:15px;
          font-weight:600;cursor:pointer;transition:all .15s ease;
          display:flex;align-items:center;gap:8px}
        #go-btn{background:#22c55e;color:#fff}
        #go-btn:hover{background:#16a34a}
        #go-btn:active{transform:scale(0.97)}
        #go-btn.running{background:#ef4444}
        #go-btn.running:hover{background:#dc2626}
        #go-btn:disabled{opacity:0.4;cursor:not-allowed}

        /* Waveform */
        #waveform{display:flex;align-items:center;gap:1.5px;height:28px;flex:1;
          justify-content:flex-end}
        .wf{width:2.5px;background:rgba(255,255,255,.1);border-radius:1.5px;
          min-height:2px;transition:height .08s ease,background .12s ease;align-self:center}

        /* Mic indicator */
        #mic-indicator{width:32px;height:32px;border-radius:50%;
          background:rgba(255,255,255,0.08);display:flex;align-items:center;
          justify-content:center;flex-shrink:0;font-size:14px}
        #mic-indicator.on{background:rgba(250,204,21,0.2)}

        /* Done overlay */
        #done-overlay{display:none;position:fixed;inset:0;background:rgba(0,0,0,0.85);
          flex-direction:column;align-items:center;justify-content:center;gap:16px;z-index:100}
        #done-overlay.show{display:flex}
        #done-overlay .check{width:64px;height:64px;border-radius:50%;background:#22c55e;
          display:flex;align-items:center;justify-content:center;
          font-size:32px;color:#fff;animation:pop .4s ease}
        #done-overlay .label{font-size:28px;font-weight:700;animation:fadeUp .4s ease .1s both}
        #done-overlay .reset-btn{margin-top:12px;background:rgba(255,255,255,0.1);
          color:#fff;border:none;border-radius:10px;padding:10px 24px;
          font-size:14px;font-weight:600;cursor:pointer}
        @keyframes pop{0%{transform:scale(0);opacity:0}
          60%{transform:scale(1.15)}100%{transform:scale(1);opacity:1}}
        @keyframes fadeUp{0%{opacity:0;transform:translateY(8px)}
          100%{opacity:1;transform:translateY(0)}}

        @media(max-width:768px){
          #editor-container{padding:16px}
          #read-text,#edit-text{font-size:16px;line-height:1.6}
          #controls{padding:12px 16px}
          .ctrl-btn{padding:10px 20px;font-size:14px}
        }
        </style>
        </head>
        <body>

        <div id="status-bar">
          <div id="status-dot"></div>
          <div id="status-text">Connecting…</div>
          <div id="progress-text"></div>
        </div>

        <div id="palette" role="toolbar" aria-label="Highlight selection"></div>
        <div id="editor-wrap">
          <div id="editor-container">
            <div id="read-text"></div>
            <div id="read-divider"></div>
            <div id="edit-text" contenteditable="plaintext-only" data-placeholder="Type or paste your script here…" spellcheck="false"></div>
          </div>
        </div>

        <div id="controls">
          <button id="go-btn" class="ctrl-btn" onclick="toggleGo()">▶ Go</button>
          <div id="waveform"></div>
          <div id="mic-indicator">🎤</div>
        </div>

        <div id="done-overlay">
          <div class="check">✓</div>
          <div class="label">Done!</div>
          <button class="reset-btn" onclick="resetAll()">New Script</button>
        </div>

        <script>
        const WSP=\(wsPort),host=location.hostname,AUTH_TOKEN='\(authToken)';
        let ws,rt,isActive=false,isRunning=false,lastReadCount=0,lockedReadText='';

        /* ---- connection ---- */
        function connect(){
          ws=new WebSocket('ws://'+host+':'+WSP);
          ws.onopen=()=>{clearTimeout(rt);
            ws.send(JSON.stringify({type:'auth',text:AUTH_TOKEN}));
            document.getElementById('status-dot').className='connected';
            document.getElementById('status-text').textContent='Connected';};
          ws.onmessage=e=>{try{handleState(JSON.parse(e.data))}catch(x){console.error(x)}};
          ws.onclose=()=>{
            document.getElementById('status-dot').className='';
            document.getElementById('status-text').textContent='Reconnecting…';
            rt=setTimeout(connect,1500);};
          ws.onerror=()=>{ws.close()};
        }

        function send(obj){
          if(ws&&ws.readyState===1)ws.send(JSON.stringify(obj));
        }

        /* ---- state handler ---- */
        function handleState(s){
          const doneEl=document.getElementById('done-overlay');

          if(!s.isActive){
            updateReadBoundary(0);
            lastReadCount=0;
            isActive=false;
            isRunning=false;
            updateGoButton();
            document.getElementById('status-dot').className='connected';
            document.getElementById('progress-text').textContent='';
            return;
          }

          if(s.isDone){
            doneEl.classList.add('show');
            isRunning=false;
            updateGoButton();
            return;
          }
          doneEl.classList.remove('show');

          isActive=true;
          isRunning=true;
          updateGoButton();

          document.getElementById('status-dot').className='active';

          // Update progress
          const pct=s.totalCharCount>0?Math.round(s.highlightedCharCount/s.totalCharCount*100):0;
          document.getElementById('progress-text').textContent=[pct+'%',s.readingCPM==null?'':s.readingCPM+' CPM · '+Math.floor(s.remainingSeconds/60)+':'+String(s.remainingSeconds%60).padStart(2,'0')].filter(Boolean).join(' · ');

          // Update read boundary
          lastReadCount=s.highlightedCharCount;
          if(!pending && s.sourceText!==undefined && !composing){
            const incoming=s.markers||[];
            const same=marks.length===incoming.length && marks.every((m,i)=>
              m.start===incoming[i].start && m.length===incoming[i].length && m.color===incoming[i].color);
            if(source!==s.sourceText || !same){
              source=s.sourceText;
              marks=incoming;
              undo.length=redo.length=0;
              draw();
            }
          }
          if(!composing && (s.sourceText===undefined || s.sourceText===source)){
            updateReadBoundary(s.readUTF16??s.highlightedCharCount);
          }

          // Waveform
          const wf=document.getElementById('waveform'),
                lv=s.audioLevels||[];
          while(wf.children.length<lv.length){
            const b=document.createElement('div');b.className='wf';wf.appendChild(b)}
          for(let i=0;i<wf.children.length;i++){
            const l=i<lv.length?lv[i]:0;
            wf.children[i].style.height=Math.max(2,l*28)+'px';
            wf.children[i].style.background=l>0.05?'rgba(250,204,21,0.7)':'rgba(255,255,255,0.1)';
          }

          // Mic indicator
          document.getElementById('mic-indicator').className=s.isListening?'on':'';
        }

        /* ---- read boundary ---- */
        const editor=document.getElementById('edit-text'), read=document.getElementById('read-text');
        const palette=document.getElementById('palette');
        const colors={yellow:'#ffdc00',green:'#34c759',blue:'#389bff',pink:'#ff3980',orange:'#ff9500',purple:'#b870ff'};
        let source='',marks=[],pending=null,composing=false,before=null;
        const undo=[],redo=[];
        function snapshot(){return {source,marks}}
        function remember(){
          undo.push(snapshot());
          if(undo.length>100)undo.shift();
          redo.length=0;
        }
        function restore(from,to){
          const entry=from.at(-1);
          if(!entry || !entry.source.startsWith(lockedReadText))return;
          to.push(snapshot());
          const at=lockedReadText.length;
          marks=[...clip(marks,0,at),...clip(entry.marks,at,entry.source.length)];
          source=entry.source;
          from.pop();
          draw();sync();
        }
        function clip(list,a,b,delta=0){
          return list.flatMap(m=>{
            const start=Math.max(a,m.start),end=Math.min(b,m.start+m.length);
            return start<end?[{start:start+delta,length:end-start,color:m.color}]:[];
          });
        }
        function selection(){
          const sel=getSelection();
          if(!sel.rangeCount)return null;
          const r=sel.getRangeAt(0);
          if(!editor.contains(r.commonAncestorContainer))return null;
          const prefix=r.cloneRange();
          prefix.selectNodeContents(editor);
          prefix.setEnd(r.startContainer,r.startOffset);
          const start=lockedReadText.length+prefix.toString().length;
          return [start,start+r.toString().length];
        }
        function paint(color){
          const range=selection();
          if(!range || range[0]===range[1])return;
          const [a,b]=range;
          remember();
          marks=[...clip(marks,0,a),...(color?[{start:a,length:b-a,color}]:[]),...clip(marks,b,source.length)];
          draw(range);sync();
        }
        function button(title,label,action,fill){
          const btn=document.createElement('button');
          btn.title=title;btn.setAttribute('aria-label',title);btn.textContent=label;
          if(fill)btn.style.backgroundColor=fill;
          btn.onpointerdown=e=>e.preventDefault();
          btn.onclick=action;
          palette.append(btn);
        }
        for(const [name,fill] of Object.entries(colors))button('Highlight '+name,'',()=>paint(name),fill);
        button('Remove highlight','×',()=>paint(null));
        button('Undo','↶',()=>restore(undo,redo));
        button('Redo','↷',()=>restore(redo,undo));
        function renderPart(el,a,b,alpha){
          el.replaceChildren();
          let pos=a;
          for(const m of clip(marks,a,b)){
            el.append(source.slice(pos,m.start));
            const span=document.createElement('span');
            span.style.backgroundColor=colors[m.color]+alpha;
            pos=m.start+m.length;
            span.textContent=source.slice(m.start,pos);
            el.append(span);
          }
          el.append(source.slice(pos,b));
          el.normalize();
        }
        function draw(saved=selection()){
          const n=lockedReadText.length;
          renderPart(read,0,n,'29');
          renderPart(editor,n,source.length,'66');
          document.getElementById('read-divider').classList.toggle('visible',n>0);
          if(!saved)return;
          function point(offset){
            let rest=Math.max(0,Math.min(offset,source.length)-n);
            const walk=document.createTreeWalker(editor,NodeFilter.SHOW_TEXT);
            while(walk.nextNode()){
              if(rest<=walk.currentNode.length)return [walk.currentNode,rest];
              rest-=walk.currentNode.length;
            }
            return [editor,0];
          }
          getSelection().setBaseAndExtent(...point(saved[0]),...point(saved[1]));
        }
        function updateReadBoundary(count){
          const next=source.slice(0,count);
          if(next===lockedReadText)return;
          const saved=selection();
          lockedReadText=next;
          draw(saved);
        }
        function sync(){
          clearTimeout(pending);
          pending=null;
          if(!isRunning)return;
          pending=setTimeout(()=>{
            pending=null;
            if(isRunning)send({type:'updateText',text:source,markers:marks,readCharCount:lastReadCount});
          },250);
        }
        editor.addEventListener('keydown',e=>{
          if((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==='z'){
            e.preventDefault();
            if(e.shiftKey)restore(redo,undo);else restore(undo,redo);
          }
        });
        editor.addEventListener('beforeinput',e=>{
          if(e.inputType==='historyUndo'||e.inputType==='historyRedo'){
            e.preventDefault();
            if(e.inputType==='historyUndo')restore(undo,redo);else restore(redo,undo);
          }else if(!composing)before=selection();
        });
        editor.addEventListener('compositionstart',()=>{before=selection();composing=true});
        editor.addEventListener('compositionend',()=>{composing=false;edited()});
        function edited(){
          if(composing)return;
          const next=lockedReadText+editor.innerText;
          if(next===source)return;
          remember();
          const delta=next.length-source.length;
          let a=before?.[0]??lockedReadText.length,b=before?.[1]??a;
          if(b+delta<a || next.slice(0,a)!==source.slice(0,a) || next.slice(b+delta)!==source.slice(b)){
            b=before?.[1]??source.length;
            if(source.slice(b)!==next.slice(b+delta))b=source.length;
            while(b>lockedReadText.length && b+delta>lockedReadText.length && source[b-1]===next[b+delta-1])b--;
            a=lockedReadText.length;
            while(a<Math.min(b,b+delta) && next[a]===source[a])a++;
          }
          const inner=marks.find(m=>m.start<=a && m.start+m.length>=b &&
            (m.start<a || m.start+m.length>b) && (a!==b || (m.start<a && m.start+m.length>b)));
          marks=[...clip(marks,0,a),...(inner && b+delta>a?[{start:a,length:b+delta-a,color:inner.color}]:[]),
            ...clip(marks,b,source.length,delta)];
          source=next;
          before=null;
          draw([b+delta,b+delta]);sync();
        }
        editor.addEventListener('input',edited);

        /* ---- go/stop ---- */
        function toggleGo(){
          if(isRunning){
            clearTimeout(pending);pending=null;updateReadBoundary(0);lastReadCount=0;
            send({type:'stop'});
            isRunning=false;
            updateGoButton();
          } else {
            const fullText=source;
            if(!fullText.trim())return;
            send({type:'setText',text:fullText,markers:marks});
            isRunning=true;
            updateGoButton();
          }
        }

        function updateGoButton(){
          const btn=document.getElementById('go-btn');
          if(isRunning){
            btn.textContent='⏹ Stop';
            btn.classList.add('running');
          } else {
            btn.textContent='▶ Go';
            btn.classList.remove('running');
          }
        }

        /* ---- reset ---- */
        function resetAll(){
          clearTimeout(pending);pending=null;
          source='';marks=[];undo.length=redo.length=0;
          document.getElementById('done-overlay').classList.remove('show');
          document.getElementById('read-text').textContent='';
          document.getElementById('edit-text').textContent='';
          document.getElementById('read-divider').classList.remove('visible');
          document.getElementById('progress-text').textContent='';
          isRunning=false;
          isActive=false;
          lastReadCount=0;
          lockedReadText='';
          updateGoButton();
        }

        // Init waveform
        const wfInit=document.getElementById('waveform');
        for(let i=0;i<20;i++){const b=document.createElement('div');
          b.className='wf';b.style.height='2px';wfInit.appendChild(b)}

        connect();
        </script>
        </body>
        </html>
        """
    }
}
