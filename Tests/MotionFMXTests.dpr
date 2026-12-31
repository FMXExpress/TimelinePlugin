program MotionFMXTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, FMX.Forms, FMX.Objects,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionBallForm in '..\Demo\MotionBallForm.pas';

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

procedure Run;
var
  Form: TBallForm;
  M: TMotionTimeline;
  Temp: TCircle;
  Saved: TMotionTracks;
begin
  Form := TBallForm.Create(nil);
  try
    M := Form.Motion;
    M.Stop;
    Check(M.Tracks.Count = 2, 'expected two streamed tracks');
    Check(M.Tracks[1].Target = Form.Ball, 'component reference');
    Check(M.Tracks[1].Channel.Count = 5, 'ball key count');
    M.Seek(15);
    Check((Form.Ball.Position.X = 110) and (Form.Ball.Position.Y = 87), 'ease in');
    M.Seek(30);
    Check(Form.Ball.Position.Y + Form.Ball.Height = Form.FloorLine.Position.Y, 'contact');
    M.Play;
    M.Stop;
    Check(M.CurrentFrame = 30, 'resume without advancing');
    M.Seek(119);
    Check(Form.Ball.Position.X = 48, 'loop seam');
    Saved := TMotionTracks.Create(nil);
    try
      Saved.Assign(M.Tracks);
      M.Tracks[1].Channel.Remove(30);
      M.Tracks := Saved;
      Check(M.Tracks[1].Channel.Count = 5, 'editor copy');
    finally
      Saved.Free;
    end;
    Temp := TCircle.Create(nil);
    try
      M.Tracks.Bind(Temp);
    finally
      Temp.Free;
    end;
    Check(M.Tracks[2].Target = nil, 'free notification');
    M.Seek(0);
  finally
    Form.Free;
  end;
end;

begin
  try
    Application.Initialize;
    Run;
    Writeln('PASS MotionFMXTests');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
