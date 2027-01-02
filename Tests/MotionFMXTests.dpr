program MotionFMXTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Diagnostics, System.Classes, FMX.Forms, FMX.Objects,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas',
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas',
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas',
  {$IFDEF MSWINDOWS}
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  {$ENDIF}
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
      Mask := True;
      OverridePivot := True;
      PivotX := 0;
      PivotY := 1;
    end;
    // Two unsigned 8-bit mono samples, 8000 Hz.
    Source.SetWave(TBytes.Create(82,73,70,70,38,0,0,0,87,65,86,69,
      102,109,116,32,16,0,0,0,1,0,1,0,64,31,0,0,64,31,0,0,1,0,8,0,
      100,97,116,97,2,0,0,0,128,255));
    Data.WriteComponent(Source);
    Data.Position := 0;
    Data.ReadComponent(Restored);
    Check((Length(Restored.WaveBytes)=46) and (Restored.WaveBytes[45]=255),'wave stream');
    Restored.SetWave(nil);
    Check(Length(Restored.WaveBytes)=0,'wave removal');
    Check(Restored.Tracks[0].Mask, 'mask stream');
    Check(Restored.Tracks[0].OverridePivot and (Restored.Tracks[0].EffectivePivotX = 0)
      and (Restored.Tracks[0].EffectivePivotY = 1), 'pivot stream');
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
    Check((Root.ChildCount = 1) and (Root.ChildAt(0) = Child), 'direct child');
    Check((Child.ChildCount = 1) and (Child.ChildAt(0) = Leaf), 'grandchild');
    Check(Leaf.ChildCount = 0, 'leaf has no children');
    Root.Seek(9);
    Check(Child.CurrentFrame = 0, 'pre-roll');
    Check(Leaf.MapParentFrame(Child.MapParentFrame(16)) = 1, 'nested preview frame');
    Check((Root.CurrentFrame = 9) and (Child.CurrentFrame = 0) and
      (Leaf.CurrentFrame = 0), 'preview mapping moved playheads');
    Root.Seek(16);
    Check((Child.CurrentFrame = 2) and (Leaf.CurrentFrame = 1), 'recursive loop');
    Child.ChildMode := mcOnce;
    Check(Child.CurrentFrame = 3, 'once holds last pose');
    Check(Child.MapParentFrame(16) = 3, 'once preview frame');
    Child.FixedFrame := 2;
    Child.ChildMode := mcFixed;
    Root.Seek(10);
    Check(Child.CurrentFrame = 2, 'fixed pose');
    Child.FrameCount := 2;
    Check(Child.CurrentFrame = 1, 'fixed clamp');
    Check((Child.MapParentFrame(9) = 0) and (Child.MapParentFrame(10) = 1),
      'fixed preview start boundary');
    Check(Probe.Calls = 0, 'seek and configuration are silent');
    try
      Root.ParentTimeline := Leaf;
      Check(False, 'cycle accepted');
    except
      on EArgumentException do ;
    end;
    Check(Root.ParentTimeline = nil, 'cycle rejection preserved tree');
    Leaf.ParentTimeline := Root;
    Check((Root.ChildCount = 2) and (Child.ChildCount = 0), 'reparent child');
    FreeAndNil(Leaf);
    Check((Root.ChildCount = 1) and (Root.ChildAt(0) = Child), 'remove freed child');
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

procedure CheckPivot;
var
  Line: TMotionTimeline;
  First, Second: TRectangle;
  Track: TMotionTrack;
  Draft: TMotionTracks;
begin
  Line := TMotionTimeline.Create(nil);
  Draft := TMotionTracks.Create(nil);
  First := TRectangle.Create(nil);
  Second := TRectangle.Create(nil);
  try
    First.RotationCenter.X := 0.25;
    First.RotationCenter.Y := 0.75;
    Second.RotationCenter.X := 0.5;
    Second.RotationCenter.Y := 0.5;
    Track := Line.Tracks.Bind(First);
    Check(not Track.OverridePivot and (Track.PivotX = 0.5) and (Track.PivotY = 0.5),
      'pivot defaults');
    Check((Track.EffectivePivotX = 0.25) and (Track.EffectivePivotY = 0.75),
      'pivot inherits target');
    Track.PivotX := 1;
    Track.PivotY := 0;
    Track.OverridePivot := True;
    Check(First.RotationCenter.X = 0.25,'pivot changed before seek');
    try
      Track.PivotX := -1;
      Check(False,'invalid pivot accepted');
    except
      on ERangeError do ;
    end;
    Line.Seek(0);
    Check((First.RotationCenter.X = 1) and (First.RotationCenter.Y = 0),'pivot applied');
    Draft.Assign(Line.Tracks);
    Check(Draft[0].OverridePivot and (Draft[0].PivotX = 1) and (Draft[0].PivotY = 0),
      'draft pivot assignment');
    Draft[0].OverridePivot := False;
    Check(First.RotationCenter.X = 1,'draft reset changed live target');
    Track.PivotX := 0.5;
    Line.Seek(1);
    Check(First.RotationCenter.X = 0.5,'pivot updated');
    Track.OverridePivot := False;
    Check((First.RotationCenter.X = 0.25) and (First.RotationCenter.Y = 0.75),
      'pivot reset after multiple seeks');
    Track.OverridePivot := True;
    Line.Seek(2);
    Track.Target := Second;
    Check(First.RotationCenter.Y = 0.75,'pivot restored on rebind');
    Line.Seek(3);
    Check(Second.RotationCenter.Y = 0,'pivot applied to new target');
    Track.Free;
    Check(Second.RotationCenter.Y = 0.5,'pivot restored on delete');
  finally
    Draft.Free;
    Line.Free;
    Second.Free;
    First.Free;
  end;
end;

procedure CheckLayers;
var
  Line: TMotionTimeline;
  Parent: TRectangle;
  Child: TCircle;
  Layer: TMotionTrack;
  Draft: TMotionTracks;
begin
  Line := TMotionTimeline.Create(nil);
  Parent := TRectangle.Create(nil);
  Draft := TMotionTracks.Create(nil);
  try
    Parent.ClipChildren := False;
    Child := TCircle.Create(Parent);
    Child.Parent := Parent;
    Layer := Line.Tracks.Bind(Parent);
    Layer.Mask := True;
    Line.Tracks.Bind(Child).Channel.Put(5,TMotionPose.AtXY(12,34),meHold);
    Check(not Parent.ClipChildren, 'draft mask affected control before evaluation');
    Line.Seek(5);
    Check(Parent.ClipChildren and (Child.Parent = Parent) and
      (Child.Position.X = 12), 'masked child position');
    Layer.Guide := True;
    Check(not Layer.Mask and not Parent.ClipChildren, 'mask restore on mode switch');
    Line.Seek(4);
    Check(not Parent.Visible, 'guide must not appear at runtime');
    Draft.Assign(Line.Tracks);
    Check(Draft[0].Guide, 'guide assignment');
    Draft[0].Guide := False;
    Check(not Parent.Visible, 'draft restored live guide');
    Layer.Guide := False;
    Check(Parent.Visible, 'guide restore');
    Parent.ClipChildren := True;
    Layer.Mask := True;
    Line.Seek(0);
    Layer.Free;
    Check(Parent.ClipChildren, 'preserve existing clip on delete');
  finally
    Draft.Free;
    Line.Free;
    Parent.Free;
  end;
end;

procedure BenchmarkLinks;
const
  Layers = 1000;
  Frames = 1000;
var
  LibraryLine, Player: TMotionTimeline;
  Row, F: Integer;
  Master, Dest: TMotionTrack;
  Watch: TStopwatch;
  Sum: Int64;
begin
  LibraryLine := TMotionTimeline.Create(nil);
  Player := TMotionTimeline.Create(nil);
  try
    for Row := 0 to Layers-1 do
    begin
      Master := TMotionTrack(LibraryLine.Tracks.Add);
      Master.TrackName := 'Layer' + IntToStr(Row);
      Master.Channel.Put(0, TMotionPose.AtXY(Row,0),meLinear);
      Master.Channel.Put(Frames-1, TMotionPose.AtXY(Row,100),meHold);
      Dest := TMotionTrack(Player.Tracks.Add);
      Dest.SourceTimeline := LibraryLine;
      Dest.SourceTrackName := Master.TrackName;
    end;
    Sum := 0;
    Watch := TStopwatch.StartNew;
    for F := 0 to Frames-1 do
      for Row := 0 to Layers-1 do
        Inc(Sum,Round(Player.Tracks[Row].EffectiveChannel.Sample(F).X));
    Watch.Stop;
    Check(Sum = Int64(Frames)*Layers*(Layers-1) div 2,'linked sample checksum');
    Writeln('1000 linked layers x 1000 frames in ',Watch.ElapsedMilliseconds,' ms');
  finally
    Player.Free;
    LibraryLine.Free;
  end;
end;

procedure CheckLinkedTracks;
var
  Source, Player: TMotionTimeline;
  Master, InstanceTrack, Duplicate: TMotionTrack;
  Shape: TCircle;
  Draft: TMotionTracks;
begin
  Source := TMotionTimeline.Create(nil);
  Player := TMotionTimeline.Create(nil);
  Shape := TCircle.Create(nil);
  Draft := TMotionTracks.Create(nil);
  try
    Master := TMotionTrack(Source.Tracks.Add);
    Master.TrackName := 'Jump';
    Master.Channel.Put(0, TMotionPose.AtXY(10, 20), meHold);
    Master.Channel.Put(5, TMotionPose.AtXY(30, 40), meHold);
    InstanceTrack := Player.Tracks.Bind(Shape);
    InstanceTrack.Channel.Put(0, TMotionPose.AtXY(7, 8), meHold);
    InstanceTrack.SourceTimeline := Source;
    InstanceTrack.SourceTrackName := 'Jump';
    Check(InstanceTrack.EffectiveChannel = Master.Channel, 'resolve linked track');
    Draft.Assign(Player.Tracks);
    Check((Draft[0].SourceTimeline = Source) and (Draft[0].SourceTrackName = 'Jump'),
      'editor copy lost link');
    Player.Seek(5);
    Check((Shape.Position.X = 30) and (Shape.Position.Y = 40) and
      (Source.CurrentFrame = 0), 'instance must sample on its own clock');
    Master.Channel.Put(5, TMotionPose.AtXY(50, 60), meHold);
    Player.Seek(5);
    Check(Shape.Position.X = 50, 'source edit did not propagate');
    Check(InstanceTrack.Channel.Sample(5).X = 7, 'source edit changed local keys');
    InstanceTrack.TrackName := 'Landing';
    Master.SourceTrackName := 'Landing';
    Master.SourceTimeline := Player;
    Check((Master.EffectiveChannel = InstanceTrack.Channel) and
      (InstanceTrack.EffectiveChannel = Master.Channel), 'links must resolve one hop');
    Master.SourceTimeline := nil;

    Duplicate := TMotionTrack(Source.Tracks.Add);
    Duplicate.TrackName := ' JUMP ';
    Check(InstanceTrack.EffectiveChannel = InstanceTrack.Channel, 'ambiguous link');
    Player.Seek(5);
    Check(Shape.Position.X = 7, 'ambiguous link must play local keys');
    Duplicate.Free;
    Master.TrackName := 'Renamed';
    Check(InstanceTrack.EffectiveChannel = InstanceTrack.Channel, 'missing link');
    Master.TrackName := 'Jump';
    Check(InstanceTrack.EffectiveChannel = Master.Channel, 'restore link after rename');
    Master.Free;
    Check(InstanceTrack.EffectiveChannel = InstanceTrack.Channel, 'removed source track');
    FreeAndNil(Source);
    Check(InstanceTrack.SourceTimeline = nil, 'source free notification');
    Check(Draft[0].SourceTimeline = nil, 'source cleanup in detached draft');
    Player.Seek(5);
    Check(Shape.Position.X = 7, 'removed source must play local keys');
  finally
    Draft.Free;
    Player.Free;
    Shape.Free;
    Source.Free;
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
    CheckLayers;
    CheckPivot;
    CheckLinkedTracks;
    if FindCmdLineSwitch('bench',True) then BenchmarkLinks;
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
