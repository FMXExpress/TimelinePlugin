program MotionHTMLTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.NetEncoding,
  FMX.Forms, FMX.Objects,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas',
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas',
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas',
  {$IFDEF MSWINDOWS}
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  {$ENDIF}
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionExport in '..\TimeLineComponent\MotionExport.pas',
  MotionHTML in '..\TimeLineComponent\MotionHTML.pas';

procedure Check(Ok: Boolean; const Msg: string);
begin
  if not Ok then raise Exception.Create(Msg);
end;

procedure Run;
var
  Line: TMotionTimeline;
  Caption: TText;
  Name, HTML: string;
  WAV: TBytes;
begin
  Name := System.IOUtils.TPath.GetTempFileName;
  Line := TMotionTimeline.Create(nil);
  try
    Caption := TText.Create(Line);
    Caption.Text := '</svg><script>alert(1)</script>';
    Line.Tracks.Bind(Caption);
    Line.Seek(2);
    Line.Loop := False;
    ExportMotionHTML(Name,Line.Tracks,12,24,Line,nil);
    HTML := TFile.ReadAllText(Name);
    Check(Pos('frames=12,fps=24,loop=false',HTML)>0,'timeline settings');
    Check(Pos('<audio',HTML)=0,'unrequested audio');
    Check(Pos('<script>alert',HTML)=0,'unescaped text');
    Check(Pos('&lt;script&gt;',HTML)>0,'missing caption');
    Check(Line.CurrentFrame=2,'export moved playhead');

    WAV := TBytes.Create(82,73,70,70,38,0,0,0,87,65,86,69,102,109,116,32,
      16,0,0,0,1,0,1,0,64,31,0,0,64,31,0,0,1,0,8,0,100,97,116,97,2,0,0,0,128,128);
    Line.Loop := True;
    ExportMotionHTML(Name,Line.Tracks,12,24,Line,WAV);
    HTML := TFile.ReadAllText(Name);
    Check(Pos('data:audio/wav;base64,' + TNetEncoding.Base64.EncodeBytesToString(WAV),HTML)>0,
      'missing audio payload');
    Check(Pos('loop=true',HTML)>0,'repeat');
    try
      ExportMotionHTML(Name,Line.Tracks,12,24,Line,TBytes.Create(0));
      Check(False,'invalid WAV accepted');
    except
      on EArgumentException do ;
    end;
    Check(TFile.ReadAllText(Name)=HTML,'invalid audio replaced file');
  finally
    Line.Free;
    TFile.Delete(Name);
  end;
end;

begin
  try
    Application.Initialize;
    Run;
    Writeln('PASS MotionHTMLTests');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
