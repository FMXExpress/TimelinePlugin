program MotionSymbolTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, FMX.Forms, FMX.Controls, FMX.Layouts, FMX.Objects,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas',
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas',
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas',
  {$IFDEF MSWINDOWS}
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  {$ENDIF}
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionSymbols in '..\TimeLineComponent\MotionSymbols.pas';

type
  TCustomCircle = class(TCircle);

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

procedure Run;
var
  Definition, Child, First, Second: TMotionTimeline;
  Host, Root, Group: TLayout;
  Ball: TCircle;
  LabelText: TText;
  Unsupported: TCustomCircle;
  Track: TMotionTrack;
  CopyRoot, CopyBall: TControl;

  procedure CheckRejected;
  var
    Unexpected: TMotionTimeline;
  begin
    try
      Unexpected := InstantiateMotionSymbol(Definition,Host);
      Unexpected.Free;
      Check(False,'Invalid symbol accepted');
    except
      on EArgumentException do ;
    end;
    Check((Host.ControlsCount = 0) and (Host.ComponentCount = 0),
      'Partial instance left after rejection');
  end;

begin
  Host := TLayout.Create(nil);
  Definition := TMotionTimeline.Create(nil);
  try
    CheckRejected;
    Root := TLayout.Create(Definition);
    Root.SetBounds(1,2,240,160);
    Group := TLayout.Create(Definition);
    Group.Parent := Root;
    Group.SetBounds(3,4,160,120);
    Ball := TCircle.Create(Definition);
    Ball.Parent := Group;
    Ball.SetBounds(5,6,20,20);
    LabelText := TText.Create(Definition);
    LabelText.Parent := Root;
    LabelText.Text := 'Decoration';

    Definition.FrameLabels.Add('End=5');
    Definition.Loop := False;
    Definition.FPS := 30;
    Track := Definition.Tracks.Bind(Root);
    Track.TrackName := 'Frame';
    Track.Mask := True;
    Track.Channel.Put(5,TMotionPose.AtXY(24,25),meHold);
    Child := TMotionTimeline.Create(Definition);
    Child.ParentStart := 2;
    Child.ParentTimeline := Definition;
    Track := Child.Tracks.Bind(Ball);
    Track.TrackName := 'Ball';
    Track.Channel.Put(3,TMotionPose.AtXY(70,80),meHold);
    Unsupported := TCustomCircle.Create(Definition);
    Unsupported.Parent := Root;
    CheckRejected;
    Unsupported.Free;
    Definition.Tracks.Bind(LabelText).TrackName := ' FRAME ';
    CheckRejected;
    Definition.Tracks[1].Free;

    First := InstantiateMotionSymbol(Definition,Host);
    Second := InstantiateMotionSymbol(Definition,Host);
    Check((Host.ControlsCount = 2) and (First.Owner = Host) and
      (First.FPS = 30) and not First.Loop and not First.Playing,'instance settings');
    CopyRoot := First.Tracks[0].Target;
    CopyBall := First.ChildAt(0).Tracks[0].Target;
    Check((CopyRoot <> Root) and (CopyRoot.Parent = Host) and
      (CopyRoot.ControlsCount = 2) and First.Tracks[0].Mask,'root clone');
    Check((CopyBall <> Ball) and (CopyBall.Parent <> Group) and
      (CopyBall.Parent.Parent = CopyRoot),'intervening container');
    Check((CopyRoot.Controls[1] is TText) and
      (TText(CopyRoot.Controls[1]).Text = 'Decoration'),'untracked child');
    First.GotoAndStop('End');
    Check((CopyRoot.Position.X = 24) and (CopyBall.Position.X = 70) and
      (Second.CurrentFrame = 0) and (Definition.CurrentFrame = 0) and
      (Ball.Position.X = 5),'independent playback');
    Track.Channel.Put(3,TMotionPose.AtXY(98,80),meHold);
    First.Seek(5);
    Check(CopyBall.Position.X = 98,'linked key update');
    First.Free;
    Check(Host.ControlsCount = 1,'early disposal');
    FreeAndNil(Definition);
    Second.Seek(5);
    Check((Second.Tracks[0].SourceTimeline = nil) and
      (Second.ChildAt(0).Tracks[0].Target.Position.X = 70),'local fallback');
  finally
    Host.Free;
    Definition.Free;
  end;
end;

begin
  try
    Application.Initialize;
    Run;
    Writeln('PASS MotionSymbolTests');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName,': ',E.Message);
      ExitCode := 1;
    end;
  end;
end.
