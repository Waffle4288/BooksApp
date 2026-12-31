import WebKit
enum SimTest {
    static func run(_ w: WKWebView) {
        let js = """
        const L=[],W=ms=>new Promise(r=>setTimeout(r,ms)),q=s=>document.querySelector(s),C=s=>{const x=q(s);if(!x)throw 'missing '+s;x.click()},T=()=>q('#toast').textContent;
        window.onerror=(m)=>L.push('ERR '+m);
        try{
        L.push('voices '+__KV.voices.length+' kv '+Object.keys(__KV));
        C('#view [data-a=get]');await W(1500);L.push('bundled: '+T());
        C('#tabs [data-v=exp]');for(const s of ['gut','ia','se']){C('.chips [data-v='+s+']');await W(9000);L.push(s+': '+document.querySelectorAll('#xl .rec').length+' books, imgs '+[...document.querySelectorAll('#xl img')].filter(i=>i.naturalWidth).length+' | '+q('#xl').innerText.slice(0,60).replace(/\\n/g,'/'));const g=q('#xl [data-a=get]');if(g){g.click();await W(14000);L.push('  get: '+T())}}
        C('.chips [data-v=gut]');await W(3000);const i=q('#q-exp');i.value='civil war';i.dispatchEvent(new Event('input',{bubbles:true}));await W(8000);L.push('search: '+q('#xl').innerText.slice(0,90).replace(/\\n/g,'/'));
        C('#tabs [data-v=home]');await W(800);C('.now [data-a=listen]');await W(4000);const a=q('#pl .line').textContent;const p1=q('#prg').value;await W(14000);L.push('listen: '+p1+' -> '+q('#prg').value+' | '+a.slice(0,50));
        C('#pl [data-a=openP]');await W(1500);L.push('reader: '+q('#rt').innerText.length+' chars, highlighted '+document.querySelectorAll('#rt .sp').length+', '+q('#pn').textContent+' top '+getComputedStyle(q('#rv')).top);
        }catch(e){L.push('FAIL '+e)}
        C('#rd [data-a=toc]');await W(600);L.push('toc: '+q('#sheet').innerText.slice(0,160).replace(/\\n/g,'/'));
        return L.join('\\n')
        """
        w.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { r in
            let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("result.txt")
            try? "\(r)".replacingOccurrences(of: "\\n", with: "\n").write(to: d, atomically: true, encoding: .utf8)
        }
    }
}
