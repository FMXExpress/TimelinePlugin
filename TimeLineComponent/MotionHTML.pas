unit MotionHTML;

interface

uses System.SysUtils, MotionTimeline;

procedure ExportMotionHTML(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline; const AudioData: TBytes);

implementation

uses System.Classes, System.NetEncoding, MotionExport;

const
  PageHead =
    '<!doctype html><html lang="en"><meta charset="utf-8">' +
    '<meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<meta http-equiv="Content-Security-Policy" content="default-src ''none''; ' +
    'media-src data:; style-src ''unsafe-inline''; script-src ''unsafe-inline''; base-uri ''none''">' +
    '<title>Motion timeline</title><style>' +
    '*{box-sizing:border-box}body{margin:0;background:#131923;color:#edf3ff;display:grid;' +
    'place-items:center;min-height:100vh;font:15px system-ui,sans-serif}' +
    'main{width:min(96vw,1100px);background:#222d40;border-radius:12px;overflow:hidden}' +
    'svg{display:block;width:100%;height:auto;max-height:80vh;background:white}' +
    'section{display:flex;align-items:center;gap:12px;padding:16px}' +
    'input{flex:1;min-width:0;accent-color:#54d6c2}button{font:inherit;min-width:5em;' +
    'padding:.5em;background:#54d6c2;color:#102231;border:0;border-radius:6px}' +
    'output{font-variant-numeric:tabular-nums}#notice:not(:empty){display:block;padding:0 16px 16px}' +
    '</style><body><main>';
  Controls =
    '<section><button type="button">Play</button>' +
    '<input type="range" aria-label="Frame" min="0" value="0">' +
    '<output></output></section><span role="status" id="notice"></span></main>';
  Player =
    'const q=s=>document.querySelector(s),stage=q("svg"),audio=q("audio"),button=q("button"),' +
    'bar=q("input"),count=q("output"),span=frames/fps;' +
    'let playing=false,at=0,start=0,ticket=0,last=-1,failed=false;' +
    'stage.pauseAnimations();bar.max=frames-1;' +
    'function show(t){at=t;const f=Math.min(frames-1,Math.floor(t*fps+1e-7));' +
    'if(f===last)return;last=f;stage.setCurrentTime((f+0.5)/fps);' +
    'bar.value=f;count.textContent=(f+1)+" / "+frames;}' +
    'function silent(){failed=true;q("#notice").textContent="Audio unavailable. Playing silently."}' +
    'function sound(){if(!audio||failed)return;' +
    'if(!playing||at>=audio.duration){audio.pause();return;}' +
    'audio.currentTime=at;audio.play().catch(e=>{if(e.name!=="AbortError")silent()})}' +
    'function pause(){playing=false;button.textContent="Play";cancelAnimationFrame(ticket);sound()}' +
    'function tick(){const now=performance.now();let t=(now-start)/1000;' +
    'if(t>=span){if(!loop){show(span);pause();return;}' +
    't%=span;start=now-t*1000;show(t);sound()}else show(t);' +
    'if(audio&&!failed&&!audio.paused&&audio.readyState>=2&&at<audio.duration&&' +
    'Math.abs(audio.currentTime-at)>0.09)audio.currentTime=at;' +
    'ticket=requestAnimationFrame(tick)}' +
    'button.onclick=()=>{if(playing){pause();return}if(at>=span)show(0);' +
    'start=performance.now()-1000*at;playing=true;button.textContent="Pause";sound();tick()};' +
    'bar.oninput=()=>{show(Number(bar.value)/fps);start=performance.now()-at*1000;sound()};' +
    'if(audio)audio.onerror=silent;show(0);</script></body></html>';

procedure ExportMotionHTML(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline; const AudioData: TBytes);
const
  ChunkSize = 3 * 16384;
var
  SVG, LoopJS: string;
  Writer: TStreamWriter;
  Chunk: TBytes;
  I, N: Integer;
begin
  if (Length(AudioData) > 0) and ((Length(AudioData) < 12) or
     (PCardinal(@AudioData[0])^ <> $46464952) or
     (PCardinal(@AudioData[8])^ <> $45564157)) then
    raise EArgumentException.Create('Expected a WAV reference');
  SVG := MotionSVGText(Tracks,Duration,FPS,Root);
  LoopJS := 'true';
  if Assigned(Root) and not Root.Loop then LoopJS := 'false';
  Writer := TStreamWriter.Create(FileName,False,TEncoding.UTF8);
  try
    Writer.Write(PageHead);
    // Only MotionExport's escaped graphics markup is inlined, never raw captions.
    Writer.Write(SVG);
    if Length(AudioData) > 0 then
    begin
      Writer.Write('<audio preload="metadata" src="data:audio/wav;base64,');
      I := 0;
      while I < Length(AudioData) do
      begin
        N := Length(AudioData)-I;
        if N > ChunkSize then N := ChunkSize;
        Chunk := Copy(AudioData,I,N);
        Writer.Write(TNetEncoding.Base64.EncodeBytesToString(Chunk).Replace(#13,'').Replace(#10,''));
        Inc(I,N);
      end;
      Writer.Write('"></audio>');
    end;
    Writer.Write(Controls);
    Writer.Write('<script>const frames='+IntToStr(Duration)+',fps='+IntToStr(FPS)+',loop='+LoopJS+';');
    Writer.Write(Player);
  finally
    Writer.Free;
  end;
end;

end.
