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

procedure CheckLabels;
var
  Source, Restored: TMotionTimeline;
  Data: TMemoryStream;
  Frame: Integer;
begin
  Source := TMotionTimeline.Create(nil);
  Restored := TMotionTimeline.Create(nil);
  Data := TMemoryStream.Create;
  try
    Source.FrameLabels.Add('Intro=0');
    Source.FrameLabels.Add('End pose = 119');
    with TMotionTrack(Source.Tracks.Add) do
    begin
      TrackName := 'Muted layer';
      Folder := 'Characters';
      Locked := True;
      Hidden := True;
    end;
    Data.WriteComponent(Source);
    Data.Position := 0;
    Data.ReadComponent(Restored);
    Check(Restored.Tracks[0].Folder = 'Characters', 'folder stream');
    Check((Restored.Tracks[0].TrackName = 'Muted layer') and
      Restored.Tracks[0].Locked and Restored.Tracks[0].Hidden, 'streamed track metadata');
    Check(Restored.TryGetLabelFrame(' END POSE ', Frame), 'streamed frame label');
    Check(Frame = 119, 'last frame label');
    Restored.GotoAndPlay('intro');
    Check(Restored.Playing and (Restored.CurrentFrame = 0), 'start at label');
    Restored.GotoAndPlay(10);
    Check(Restored.Playing and (Restored.CurrentFrame = 10), 'jump while playing');
    try
      Restored.GotoAndStop('missing');
      Check(False, 'missing label accepted');
    except
      on EArgumentException do ;
    end;
    Check(Restored.Playing and (Restored.CurrentFrame = 10), 'failed jump preserves playback');
    Restored.GotoAndStop('End pose');
    Check(not Restored.Playing and (Restored.CurrentFrame = 119), 'stop at label');
    Restored.GotoAndStop(0);
    Restored.FrameCount := 119;
    Check(not Restored.TryGetLabelFrame('End pose', Frame), 'label outside duration');
    Restored.FrameLabels.Add('INTRO=8');
    Check(not Restored.TryGetLabelFrame('Intro', Frame), 'duplicate label');
    Check(Frame = -1, 'failure sentinel');
    Restored.FrameLabels.Add('Bad=oops');
    Restored.FrameLabels.Add('Negative=-1');
    Check(not Restored.TryGetLabelFrame('Bad', Frame), 'invalid frame');
    Check(not Restored.TryGetLabelFrame('Negative', Frame), 'negative frame');
    Check(not Restored.TryGetLabelFrame('  ', Frame), 'blank label');
  finally
    Data.Free;
    Restored.Free;
    Source.Free;
  end;
end;

type
  TFrameProbe = class
    Calls: Integer;
    procedure CountFrame(Sender: TObject);
  end;

procedure TFrameProbe.CountFrame(Sender: TObject);
begin
  Inc(Calls);
end;

procedure CheckNested;
var
  Root, Child, Leaf: TMotionTimeline;
  Probe: TFrameProbe;
begin
  Root := TMotionTimeline.Create(nil);
  Child := TMotionTimeline.Create(nil);
  Leaf := TMotionTimeline.Create(nil);
  Probe := TFrameProbe.Create;
  try
    Child.FrameCount := 4;
    Child.ParentStart := 10;
    Child.OnFrame := Probe.CountFrame;
    Child.Play;
    Child.ParentTimeline := Root;
    Child.Play;
    Check(not Child.Playing, 'child clock must remain stopped');
    Leaf.ParentTimeline := Child;
    Leaf.ParentStart := 1;
    Root.Seek(9);
    Check(Child.CurrentFrame = 0, 'pre-roll');
    Root.Seek(16);
    Check((Child.CurrentFrame = 2) and (Leaf.CurrentFrame = 1), 'recursive loop');
    Child.ChildMode := mcOnce;
    Check(Child.CurrentFrame = 3, 'once holds last pose');
    Child.FixedFrame := 2;
    Child.ChildMode := mcFixed;
    Root.Seek(10);
    Check(Child.CurrentFrame = 2, 'fixed pose');
    Child.FrameCount := 2;
    Check(Child.CurrentFrame = 1, 'fixed clamp');
    Check(Probe.Calls = 0, 'seek and configuration are silent');
    try
      Root.ParentTimeline := Leaf;
      Check(False, 'cycle accepted');
    except
      on EArgumentException do ;
    end;
    Check(Root.ParentTimeline = nil, 'cycle rejection preserved tree');
    FreeAndNil(Leaf);
    Root.Seek(0);
    Check(Child.CurrentFrame = 0, 'reverse to pre-roll');
    FreeAndNil(Root);
    Check(Child.ParentTimeline = nil, 'parent cleanup');
    Child.Play;
    Check(Child.Playing, 'detached child clock');
  finally
    Leaf.Free;
    Child.Free;
    Root.Free;
    Probe.Free;
  end;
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
    Check((M.Tracks[1].DisplayName = Form.Ball.Name) and
      not M.Tracks[1].Locked and not M.Tracks[1].Hidden, 'track defaults');
    M.Seek(15);
    Check((Form.Ball.Position.X = 110) and (Form.Ball.Position.Y = 87), 'ease in');
    M.FrameLabels.Add('Contact=30');
    M.GotoAndStop('Contact');
    Check(Form.Ball.Position.Y + Form.Ball.Height = Form.FloorLine.Position.Y, 'contact');
    M.Play;
    M.Stop;
    Check(M.CurrentFrame = 30, 'resume without advancing');
    M.Seek(119);
    Check(Form.Ball.Position.X = 48, 'loop seam');
    Saved := TMotionTracks.Create(nil);
    try
      M.Tracks[1].TrackName := 'Hero';
      M.Tracks[1].Folder := 'Actors';
      M.Tracks[1].Locked := True;
      M.Tracks[1].Hidden := True;
      Saved.Assign(M.Tracks);
      M.Tracks[1].Channel.Remove(30);
      M.Tracks := Saved;
      Check(M.Tracks[1].Channel.Count = 5, 'editor copy');
      Check(M.Tracks[1].Folder = 'Actors', 'folder assign');
      Check((M.Tracks[1].DisplayName = 'Hero') and M.Tracks[1].Locked and
        M.Tracks[1].Hidden, 'editor metadata copy');
      M.Seek(15);
      Check(not Form.Ball.Visible and Form.FloorLine.Visible, 'mute only selected track');
      M.Tracks[1].Hidden := False;
      M.Seek(15);
      Check(Form.Ball.Visible and (Form.Ball.Position.X = 110), 'locked track still plays');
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
    CheckLabels;
    CheckNested;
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
