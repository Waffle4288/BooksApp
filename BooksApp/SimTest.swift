import WebKit
import AVFoundation
enum SimTest {
    static func run(_ w: WKWebView) {
        let js = """
        const L=[],W=ms=>new Promise(r=>setTimeout(r,ms)),q=s=>document.querySelector(s),C=s=>{const x=q(s);if(!x)throw 'missing '+s;x.click()},T=()=>q('#toast').textContent;
        window.onerror=(m)=>L.push('ERR '+m);
        try{
        L.push('voices '+__KV.voices.length+' kv '+Object.keys(__KV));
        C('#view [data-a=get]');await W(1500);L.push('bundled: '+T());
        C('#tabs [data-v=exp]');for(const s of ['gut']){C('.chips [data-v='+s+']');await W(9000);L.push(s+': '+document.querySelectorAll('#xl .rec').length+' books, imgs '+[...document.querySelectorAll('#xl img')].filter(i=>i.naturalWidth).length+' | '+q('#xl').innerText.slice(0,60).replace(/\\n/g,'/'));const g=q('#xl [data-a=get]');if(g){g.click();await W(14000);L.push('  get: '+T())}}
        C('.chips [data-v=gut]');await W(3000);const i=q('#q-exp');i.value='civil war';i.dispatchEvent(new Event('input',{bubbles:true}));await W(8000);L.push('search: '+q('#xl').innerText.slice(0,90).replace(/\\n/g,'/'));
        C('#tabs [data-v=home]');await W(800);C('.now [data-a=listen]');await W(4000);const a=q('#pl .line').textContent;const p1=q('#prg').value;await W(14000);L.push('listen: '+p1+' -> '+q('#prg').value+' | '+a.slice(0,50));
        C('#pl [data-a=openP]');await W(1500);L.push('reader: '+q('#rt').innerText.length+' chars, highlighted '+document.querySelectorAll('#rt .sp').length+', '+q('#pn').textContent+' top '+getComputedStyle(q('#rv')).top);
        }catch(e){L.push('FAIL '+e)}
        C('#rd [data-a=toc]');await W(600);L.push('toc: '+q('#sheet').innerText.slice(0,160).replace(/\\n/g,'/'));
        return L.join('\\n')
        """
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        w.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { r in
            var log = "\(r)".replacingOccurrences(of: "\\n", with: "\n")
            Task {
                do {
                    let t0 = Date()
                    log += "\nBUNDLED \(NeuralVoice.bundled?.path ?? "none") size:"
                    let e = FileManager.default.enumerator(at: NeuralVoice.bundled ?? NeuralVoice.root, includingPropertiesForKeys: [.fileSizeKey])
                    var size = 0
                    while let u = e?.nextObject() as? URL { size += (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
                    log += "\nNAT downloaded in \(Date().timeIntervalSince(t0))s, \(size / 1_000_000) MB, voices \(NeuralVoice.names())"
                    let text = "The cold passed reluctantly from the earth, and the retiring fogs revealed an army stretched out on the hills, resting. As the landscape changed from brown to green, the army awakened, and began to tremble with eagerness at the noise of rumors."
                    for v in NeuralVoice.names().filter({ ["en_us_Easton","en_gb_Hugh","characters_Captain Silas Blackwater"].contains($0) }).prefix(3) {
                        let t = Date(), x = try await NeuralVoice.speak(text, voice: NeuralVoice.prefix + v)
                        let n = Double(x.count) / 24000
                        log += "\n  \(v): \(String(format: "%.1f", n))s audio in \(String(format: "%.1f", Date().timeIntervalSince(t)))s peak \(x.map(abs).max() ?? 0)"
                        let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
                        let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(x.count))!
                        b.frameLength = AVAudioFrameCount(x.count)
                        for i in x.indices { b.floatChannelData![0][i] = x[i] }
                        try AVAudioFile(forWriting: docs.appendingPathComponent("\(v).wav"), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16], commonFormat: .pcmFormatFloat32, interleaved: false).write(from: b)
                    }
                } catch { log += "\nNAT ERROR \(error)" }
                let js2 = """
                const W=ms=>new Promise(r=>setTimeout(r,ms)),q=s=>document.querySelector(s);let o='';
                q('#sheet').click();q('[data-a=closeR]')?.click();await W(500);o+='default '+(await 0,localStorage&&'')+[...document.querySelectorAll('[data-k=voice]')].length+' nat '+__KV.nat+' ';q('#tabs [data-v=set]').click();q('[data-v=audio]').click();await W(300);o+='sel '+q('[data-k=voice]').value+' getrow '+!!q('[data-a=natget]')+' ';
                const m=q('#mini .g');o+='voice '+(window.__KV.voices[0]||{}).label;const a=q('#prg').value;await W(3000);const b=q('#prg').value;await W(20000);
                const st=await webkit.messageHandlers.n.postMessage({op:'state'});return o+' | '+a+' -> '+b+' -> '+q('#prg').value+' | '+JSON.stringify(st)
                """
                await MainActor.run {
                    w.callAsyncJavaScript(js2, arguments: ["v": Narrator.voices()], in: nil, in: .page) { r in
                        log += "\nNAT play: \(r)"
                        try? log.write(to: docs.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
                    }
                }
            }
        }
    }
}
