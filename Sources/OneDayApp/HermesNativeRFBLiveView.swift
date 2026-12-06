import OneDayDesign
import SwiftUI
import UIKit
import WebKit

/// 零外部依赖原生 RFB 3.8 WebSocket 实时画面渲染器（Raw + CopyRect 编码，直连 Hermes `/api/display/ws`）
struct HermesNativeRFBLiveView: UIViewRepresentable {
    let wsURL: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(white: 0.08, alpha: 1)
        webView.scrollView.isScrollEnabled = false
        loadRFBViewer(in: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastURL != wsURL {
            context.coordinator.lastURL = wsURL
            loadRFBViewer(in: uiView)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(lastURL: wsURL) }

    final class Coordinator {
        var lastURL: URL
        init(lastURL: URL) { self.lastURL = lastURL }
    }

    private func loadRFBViewer(in webView: WKWebView) {
        let escaped = wsURL.absoluteString
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
        <style>html,body{margin:0;padding:0;width:100%;height:100%;background:\(PaletteCSS.hex(DesignTokens.pageBackground, dark: false));overflow:hidden;
        @media (prefers-color-scheme: dark){html,body{background:\(PaletteCSS.hex(DesignTokens.pageBackground, dark: true))}}display:flex;align-items:center;justify-content:center;font-family:-apple-system,sans-serif;}
        canvas{max-width:100%;max-height:100%;object-fit:contain;display:block;}
        #st{position:fixed;top:8px;left:8px;background:rgba(0,0,0,.62);color:#e5e5ea;font-size:11px;padding:4px 8px;border-radius:99px;backdrop-filter:blur(6px);}</style>
        </head><body><div id="st">连接原生桌面流…</div><canvas id="c"></canvas><script>
        const st=document.getElementById('st'),cv=document.getElementById('c'),ctx=cv.getContext('2d');
        let buf=new Uint8Array(0),phase=0,W=0,H=0;
        function append(ab){const a=new Uint8Array(ab),n=new Uint8Array(buf.length+a.length);n.set(buf);n.set(a,buf.length);buf=n;}
        function take(n){const s=buf.slice(0,n);buf=buf.slice(n);return s;}
        const ws=new WebSocket("\(escaped)");ws.binaryType='arraybuffer';
        function reqUpdate(inc){const b=new Uint8Array(10);const v=new DataView(b.buffer);b[0]=3;b[1]=inc?1:0;v.setUint16(2,0);v.setUint16(4,0);v.setUint16(6,W);v.setUint16(8,H);ws.send(b);}
        ws.onopen=()=>{st.textContent='RFB 握手中…';};
        ws.onclose=(e)=>{st.textContent='已断开 ('+e.code+(e.reason?' '+e.reason:'')+')';};
        ws.onerror=()=>{st.textContent='连接异常，请重连';};
        ws.onmessage=(ev)=>{append(ev.data);pump();};
        function pump(){
          while(true){
            if(phase===0){if(buf.length<12)return;take(12);ws.send(new TextEncoder().encode('RFB 003.008\\n'));phase=1;}
            else if(phase===1){if(buf.length<1)return;const cnt=buf[0];if(buf.length<1+cnt)return;take(1+cnt);ws.send(new Uint8Array([1]));phase=2;}
            else if(phase===2){if(buf.length<4)return;const res=new DataView(take(4).buffer).getUint32(0);if(res!==0){st.textContent='鉴权拒绝';return;}ws.send(new Uint8Array([1]));phase=3;}
            else if(phase===3){
              if(buf.length<24)return;const dv=new DataView(buf.buffer,buf.byteOffset);
              const nameLen=dv.getUint32(20);if(buf.length<24+nameLen)return;
              W=dv.getUint16(0);H=dv.getUint16(2);take(24+nameLen);
              cv.width=W;cv.height=H;
              const pf=new Uint8Array(20);const pv=new DataView(pf.buffer);pf[0]=0;pf[4]=32;pf[5]=24;pf[6]=0;pf[7]=1;pv.setUint16(8,255);pv.setUint16(10,255);pv.setUint16(12,255);pf[14]=0;pf[15]=8;pf[16]=16;ws.send(pf);
              const enc=new Uint8Array(12);const ev2=new DataView(enc.buffer);enc[0]=2;ev2.setUint16(2,2);ev2.setInt32(4,0);ev2.setInt32(8,1);ws.send(enc);
              st.textContent=W+'×'+H+' · 实时';phase=4;reqUpdate(false);
            } else if(phase===4){
              if(buf.length<1)return;const t=buf[0];
              if(t===0){
                if(buf.length<4)return;const nRects=new DataView(buf.buffer,buf.byteOffset).getUint16(2);
                let off=4;
                for(let i=0;i<nRects;i++){
                  if(buf.length<off+12)return;const rv=new DataView(buf.buffer,buf.byteOffset+off);
                  const rw=rv.getUint16(4),rh=rv.getUint16(6),re=rv.getInt32(8);off+=12;
                  if(re===0){const need=rw*rh*4;if(buf.length<off+need)return;off+=need;}
                  else if(re===1){if(buf.length<off+4)return;off+=4;}
                  else{st.textContent='不支持编码 '+re;return;}
                }
                const frame=take(off);let p=4;
                for(let i=0;i<nRects;i++){
                  const rv=new DataView(frame.buffer,frame.byteOffset+p);
                  const rx=rv.getUint16(0),ry=rv.getUint16(2),rw=rv.getUint16(4),rh=rv.getUint16(6),re=rv.getInt32(8);p+=12;
                  if(re===0){
                    const d=ctx.createImageData(rw,rh);const dst=d.data;
                    for(let k=0;k<rw*rh*4;k+=4){dst[k]=frame[p+k];dst[k+1]=frame[p+k+1];dst[k+2]=frame[p+k+2];dst[k+3]=255;}
                    ctx.putImageData(d,rx,ry);p+=rw*rh*4;
                  } else if(re===1){
                    const sx=new DataView(frame.buffer,frame.byteOffset+p).getUint16(0);
                    const sy=new DataView(frame.buffer,frame.byteOffset+p).getUint16(2);
                    ctx.drawImage(cv,sx,sy,rw,rh,rx,ry,rw,rh);p+=4;
                  }
                }
                reqUpdate(true);
              } else if(t===1){if(buf.length<6)return;const cnt=new DataView(buf.buffer,buf.byteOffset).getUint16(4);if(buf.length<6+cnt*6)return;take(6+cnt*6);}
              else if(t===2){take(1);}
              else if(t===3){if(buf.length<8)return;const l=new DataView(buf.buffer,buf.byteOffset).getUint32(4);if(buf.length<8+l)return;take(8+l);}
              else{return;}
            }
          }
        }
        </script></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }
}
