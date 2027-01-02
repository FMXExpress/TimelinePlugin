program MotionHarness;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.Math, System.Types, Winapi.Windows,
  FMX.Forms, FMX.Objects,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.Menus, Vcl.ExtCtrls, Vcl.Graphics,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas',
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas',
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas',
  MotionSceneEditor in '..\TimeLineComponent\MotionSceneEditor.pas',
  MotionPresets in '..\TimeLineComponent\MotionPresets.pas',
  MotionClips in '..\TimeLineComponent\MotionClips.pas',
  MotionLibrary in '..\TimeLineComponent\MotionLibrary.pas',
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  MotionExport in '..\TimeLineComponent\MotionExport.pas',
  MotionGIF in '..\TimeLineComponent\MotionGIF.pas',
  MotionAVI in '..\TimeLineComponent\MotionAVI.pas',
  MotionGallery in '..\TimeLineComponent\MotionGallery.pas',
  MotionLanes in '..\TimeLineComponent\MotionLanes.pas',
  MotionGraph in '..\TimeLineComponent\MotionGraph.pas',
  MotionHTML in '..\TimeLineComponent\MotionHTML.pas',
  MotionSymbols in '..\TimeLineComponent\MotionSymbols.pas',
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionCurveEditor in '..\TimeLineComponent\MotionCurveEditor.pas',
  MotionPreview in '..\TimeLineComponent\MotionPreview.pas',
  MotionEditor in '..\TimeLineComponent\MotionEditor.pas';

type
  TDriver = class
    Timer: Vcl.ExtCtrls.TTimer;
    Pass: Integer;
    Failure: string;
    ApplyCount: Integer;
    AppliedDuration: Integer;
    EmbeddedLine: TMotionTimeline;
    procedure Applied(Sender: TObject);
    procedure TestEmbedded(Line: TMotionTimeline);
    procedure Drive(Sender: TObject);
    procedure Run(Line: TMotionTimeline);
  end;

procedure Check(Condition: Boolean; const Reason: string);
begin
  if not Condition then raise Exception.Create(Reason);
end;

procedure Press(F: Vcl.Forms.TForm; const Title: string);
var
  I: Integer;
begin
  for I := 0 to F.ComponentCount - 1 do
    if (F.Components[I] is TButton) and (TButton(F.Components[I]).Caption = Title) then
    begin
      TButton(F.Components[I]).Click;
      Exit;
    end;
  raise Exception.Create('Button missing: ' + Title);
end;

function NamedCheckBox(F: Vcl.Forms.TForm; const Name: string): TCheckBox;
begin
  Result := F.FindComponent(Name) as TCheckBox;
  Check(Assigned(Result), 'Checkbox missing: ' + Name);
end;

procedure TestPreviewControls(Editor: Vcl.Forms.TForm; Line: TMotionTimeline);
var
  Grid, Stage: TPaintBox;
  Solo, Onion: TCheckBox;
  OriginalFrame: Integer;
  Menu: TMenuItem;
  function ByTag(Parent: TMenuItem; ID: Integer): TMenuItem;
  var
    I: Integer;
  begin
    if Parent.Tag = ID then Exit(Parent);
    for I := 0 to Parent.Count - 1 do
    begin
      Result := ByTag(Parent.Items[I],ID);
      if Assigned(Result) then Exit;
    end;
    Result := nil;
  end;
  procedure MenuAction(ID: Integer);
  var
    Item: TMenuItem;
  begin
    Item := ByTag(Grid.PopupMenu.Items,ID);
    Check(Assigned(Item), Format('Missing context command %d',[ID]));
    Item.Click;
  end;
  procedure Scrub(Frame: Integer);
  var
    X: Integer;
  begin
    X := 156 + 16 * Frame;
    Grid.OnMouseDown(Grid, mbLeft, [ssLeft], X, 10);
    Grid.OnMouseUp(Grid, mbLeft, [], X, 10);
  end;
begin
  Grid := Editor.FindComponent('FrameGrid') as TPaintBox;
  Stage := Editor.FindComponent('MotionStage') as TPaintBox;
  Check(Assigned(Grid) and Assigned(Stage), 'Embedded surfaces missing');
  Solo := NamedCheckBox(Editor, 'SoloTrack');
  Onion := NamedCheckBox(Editor, 'OnionSkin');
  OriginalFrame := Line.CurrentFrame;
  MenuAction(43);
  Grid.Repaint;
  Check(not MotionPanelDirty(Editor), 'Folding dirtied the draft');
  MenuAction(46);
  Grid.PopupMenu.OnPopup(Grid.PopupMenu);
  Menu := ByTag(Grid.PopupMenu.Items,55);
  Check(Assigned(Menu) and (Menu.Count = 1),'Symbol menu missing');
  Menu.Items[0].Click;
  Check(MotionPanelDirty(Editor) and (Line.Tracks[1].SourceTimeline = nil),'Symbol leaked');
  Press(Editor,'Revert');
  MenuAction(49);
  MenuAction(50);
  Check(MotionPanelDirty(Editor) and not Line.Tracks[0].Guide and not Line.Tracks[0].Mask,
    'Layer flags leaked');
  Press(Editor,'Revert');
  Grid.PopupMenu.OnPopup(Grid.PopupMenu);
  Menu := ByTag(Grid.PopupMenu.Items,54);
  Check(Assigned(Menu) and (Menu.Count = 3), 'Named track menu missing');
  Menu.Items[0].Click;
  Check(MotionPanelDirty(Editor) and (Line.Tracks[0].SourceTimeline = nil),
    'Link must stay in draft');
  Press(Editor, 'F5 Extend');
  MenuAction(47);
  Press(Editor, 'Undo');
  MenuAction(48);
  Press(Editor, 'Revert');
  Check(not MotionPanelDirty(Editor) and (Line.ChildAt(0).Tracks[0].Channel.Count = 3),
    'Link actions changed the source keys');
  Press(Editor, 'FMX preview');
  Scrub(3);
  Press(Editor, 'Mark in');
  Scrub(9);
  Press(Editor, 'Mark out');
  Scrub(6);
  Solo.Checked := True;
  Onion.Checked := True;
  Grid.Repaint;
  Stage.Repaint;
  Check(not MotionPanelDirty(Editor), 'Preview controls marked draft dirty');
  Press(Editor, 'Play / II');
  Press(Editor, 'Play / II');
  Press(Editor, 'Full range');
  Solo.Checked := False;
  Onion.Checked := False;
  Scrub(0);
  Check(not MotionPanelDirty(Editor) and (Line.CurrentFrame = OriginalFrame),
    'Preview reset edited draft or runtime position');
end;

procedure TDriver.Applied(Sender: TObject);
begin
  Inc(ApplyCount);
  AppliedDuration := EmbeddedLine.FrameCount;
end;

procedure TDriver.TestEmbedded(Line: TMotionTimeline);
var
  Host, Editor: Vcl.Forms.TForm;
  InitialDuration: Integer;
  RecordTimer: Vcl.ExtCtrls.TTimer;
  Ground: TMotionTarget;
  OriginalX: Single;
begin
  InitialDuration := Line.FrameCount;
  EmbeddedLine := Line;
  ApplyCount := 0;
  Host := Vcl.Forms.TForm.CreateNew(nil);
  try
    Host.ClientWidth := 1100;
    Host.ClientHeight := 720;
    Host.Show;
    Editor := CreateMotionPanel(Host, Line, Applied);
    Check((Editor.Parent = Host) and (Editor.Owner = Host) and Editor.Visible,
      'Embedded editor must be a visible child owned by the host');
    TestPreviewControls(Editor, Line);
    Check((ApplyCount = 0) and (Line.FrameCount = InitialDuration),
      'Preview changed source or triggered Apply');
    Press(Editor, 'F5 Extend');
    Check((ApplyCount = 0) and (Line.FrameCount = InitialDuration),
      'Draft leaked into source before first apply');
    Press(Editor, 'Apply');
    Check((ApplyCount = 1) and (AppliedDuration = InitialDuration + 1)
      and Editor.Visible, 'First apply must commit before notifying and stay open');
    Press(Editor, 'F5 Extend');
    Press(Editor, 'Apply');
    Check((ApplyCount = 2) and (AppliedDuration = InitialDuration + 2)
      and Editor.Visible, 'Second apply lost edits or closed the panel');

    // An external Object Inspector change must survive discarding the draft.
    Press(Editor, 'Drop track');
    Line.FrameCount := InitialDuration + 10;
    Press(Editor, 'Apply');
    Check((ApplyCount = 2) and (Line.Tracks.Count = 2), 'External edit was overwritten');
    Press(Editor, 'Revert');
    Check((ApplyCount = 2) and (Line.FrameCount = InitialDuration + 10)
      and (Line.Tracks.Count = 2) and Editor.Visible, 'Revert wrote to source');
    Press(Editor, 'F5 Extend');
    Press(Editor, 'Apply');
    Check((ApplyCount = 3) and (AppliedDuration = InitialDuration + 11)
      and (Line.Tracks.Count = 2), 'Revert did not reload current source');
    Ground := Line.Tracks[1].Target;
    OriginalX := Ground.Position.X;
    SelectMotionTarget(Editor, Ground);
    NamedCheckBox(Editor, 'AutoKey').Checked := True;
    RecordTimer := Editor.FindComponent('RecordTimer') as Vcl.ExtCtrls.TTimer;
    Check(Assigned(RecordTimer) and Assigned(RecordTimer.OnTimer), 'Record timer missing');
    RecordTimer.OnTimer(RecordTimer);
    Ground.Position.X := OriginalX + 20;
    RecordTimer.OnTimer(RecordTimer);
    Check(MotionPanelDirty(Editor) and (Line.Tracks[1].Channel.Sample(0).X = OriginalX),
      'Auto key did not isolate the draft');
    Press(Editor, 'Apply');
    Check((ApplyCount = 4) and (Line.Tracks[1].Channel.Sample(0).X = OriginalX + 20),
      'Selected track did not record the target');
    Press(Editor, 'FMX preview');
    Check(Ground.Position.X = OriginalX + 20, 'Preview modified source');
    Press(Editor, 'Drop track');
    Press(Editor, 'Play / II');
    // The host must destroy its playing child without committing pending edits.
  finally
    Host.Free;
    EmbeddedLine := nil;
  end;
  Check((ApplyCount = 4) and (Line.Tracks.Count = 2)
    and (Line.FrameCount = InitialDuration + 11), 'Closing host changed source');
end;

procedure Snapshot(F: Vcl.Forms.TForm; const Name: string);
var
  B: Vcl.Graphics.TBitmap;
begin
  if not FindCmdLineSwitch('capture', True) then Exit;
  B := F.GetFormImage;
  try
    B.SaveToFile(Name + '.bmp');
  finally
    B.Free;
  end;
end;

procedure TDriver.Drive(Sender: TObject);
var
  F: Vcl.Forms.TForm;
  I: Integer;
  Grid, Stage: TPaintBox;
  procedure Gesture(Box: TPaintBox; X,Y,DX,DY: Integer);
  begin
    Box.OnMouseDown(Box, mbLeft, [ssLeft], X,Y);
    Box.OnMouseMove(Box, [ssLeft], X+DX,Y+DY);
    Box.OnMouseUp(Box, mbLeft, [], X+DX,Y+DY);
  end;
  procedure Key(Code: Word);
  begin
    F.OnKeyDown(F,Code,[]);
    Check(Code = 0, 'Shortcut ignored');
  end;
begin
  Timer.Enabled := False;
  // On an unattended desktop the visible modal window may lack OS focus.
  // Pick the expected dialog directly so the timer can still close it.
  F := nil;
  for I := 0 to Screen.FormCount - 1 do
    if Screen.Forms[I].Visible and
      (((Pass = 2) and (Screen.Forms[I].Caption = 'Custom easing')) or
       ((Pass = 3) and Assigned(Screen.Forms[I].FindComponent('GraphPlot'))) or
       ((Pass < 2) and Assigned(Screen.Forms[I].FindComponent('FrameGrid')))) then
    begin
      F := Screen.Forms[I];
      Break;
    end;
  if F = nil then F := Screen.ActiveForm;
  try
    Check(Assigned(F), 'No active window');
    if Pass = 3 then
    begin
      Check(Assigned(F.FindComponent('GraphValue')), 'Property graph missing');
      (F.FindComponent('GraphValue') as TEdit).Text := '56';
      (F.FindComponent('GraphSet') as TButton).Click;
      Snapshot(F,'graph');
      (F.FindComponent('GraphApply') as TButton).Click;
      Exit;
    end;
    if Pass = 2 then
    begin
      Check(F.Caption = 'Custom easing', 'Curve editor missing');
      Press(F,'Ease out');
      Snapshot(F,'curve');
      Press(F,'Apply');
      Exit;
    end;
    Grid := F.FindComponent('FrameGrid') as TPaintBox;
    Stage := F.FindComponent('MotionStage') as TPaintBox;
    Check(Assigned(Grid) and Assigned(Stage), 'Editor surfaces missing');
    Check((Grid.Width > 600) and (Grid.Height > 80) and (Stage.Height > 100),
      'Editor layout collapsed');
    Stage.Repaint;
    if FindCmdLineSwitch('screens',True) then
    begin
      Snapshot(F,'timeline');
      Press(F,'Lanes');
      F.Repaint;
      Snapshot(F,'lanes');
      Press(F,'Lanes');
      Pass := 2;
      Timer.Enabled := True;
      Press(F,'Edit curve...');
      Timer.Enabled := False;
      if Failure<>'' then raise Exception.Create(Failure);
      Pass := 3;
      for I := 0 to Grid.PopupMenu.Items.Count-1 do
        if Grid.PopupMenu.Items[I].Tag=62 then
        begin
          Timer.Enabled := True;
          Grid.PopupMenu.Items[I].Click;
          Timer.Enabled := False;
          Break;
        end;
      Press(F,'Cancel');
      Exit;
    end;
    if Pass = 0 then
    begin
      Key(VK_F5);
      Press(F,'Drop track');
      Press(F,'Cancel');
      Exit;
    end;
    // At default zoom the first key is centered at x=156, y=39.
    Press(F,'Lock / free');
    Key(VK_F5);
    Press(F,'Lock / free');
    Gesture(Grid,156+16*10,39,0,0);
    Key(VK_F6);
    Gesture(Stage,80,80,35,20);
    Gesture(Grid,156+16*10,39,16*2,0);
    Press(F,'Undo');
    Press(F,'Redo');
    Gesture(Grid,156+16*15,39,0,0);
    Key(VK_F7);
    Key(VK_HOME);
    Gesture(Grid,156,65,0,0);
    Press(F,'Apply preset (frames)');
    Gesture(Grid,156,39,0,0);
    NamedCheckBox(F, 'PathMode').Checked := True;
    Gesture(Stage,110,100,35,30);
    Press(F,'Straighten');
    Press(F,'Undo');
    Pass := 2;
    Timer.Enabled := True;
    Press(F,'Edit curve...');
    Timer.Enabled := False;
    if Failure <> '' then raise Exception.Create(Failure);
    F.Repaint;
    Snapshot(F,'timeline');
    Pass := 3;
    Timer.Enabled := True;
    for I := 0 to Grid.PopupMenu.Items.Count-1 do
      if Grid.PopupMenu.Items[I].Tag = 62 then
      begin
        Grid.PopupMenu.Items[I].Click;
        Break;
      end;
    Timer.Enabled := False;
    if Failure <> '' then raise Exception.Create(Failure);
    Press(F,'Apply');
  except
    on E: Exception do
    begin
      Failure := E.Message;
      if Assigned(F) then F.ModalResult := mrCancel;
    end;
  end;
end;

procedure TestLanes(Line: TMotionTimeline);
const
  Initial = '0:0:48;0:12:96;1:6:72';
var
  Host, Editor: Vcl.Forms.TForm;
  TestLine: TMotionTimeline;
  Lanes: TMotionLanes;
  Stage: TPaintBox;
  Keys: TMotionProperties;
begin
  Host := Vcl.Forms.TForm.CreateNew(nil);
  try
    TestLine := TMotionTimeline.Create(Host);
    TestLine.Tracks.Assign(Line.Tracks);
    TestLine.Tracks[0].PropertyKeys := Initial;
    Host.ClientWidth := 1100;
    Host.ClientHeight := 720;
    Host.Show;
    Editor := CreateMotionPanel(Host,TestLine,nil);
    Press(Editor,'Lanes');
    Lanes := Editor.FindComponent('PropertyLanes') as TMotionLanes;
    Check(Assigned(Lanes) and Lanes.Visible and Assigned(Lanes.OnEdit),
      'Property lanes missing');
    Lanes.OnEdit(Lanes,0,0,12,2);
    Check(not MotionPanelDirty(Editor),'Occupied lane key allowed a move');
    Lanes.OnEdit(Lanes,0,0,6,2);
    Check(MotionPanelDirty(Editor) and (TestLine.Tracks[0].PropertyKeys=Initial),
      'Lane move leaked into source');
    Lanes.OnEdit(Lanes,0,6,9,3);
    Lanes.OnEdit(Lanes,0,12,12,4);
    Press(Editor,'Undo');
    Press(Editor,'Apply');
    Keys := TMotionProperties.Create(TestLine.Tracks[0].PropertyKeys);
    try
      Check((Keys.Count(0)=3) and not Keys.HasKey(0,0) and Keys.HasKey(0,6)
        and Keys.HasKey(0,9) and Keys.HasKey(0,12),'Lane move, duplicate or undo');
      Check((Keys.ValueAt(0,6)=48) and (Keys.ValueAt(0,9)=48)
        and (Keys.ValueAt(0,12)=96),'Lane value changed');
      Check((Keys.Count(1)=1) and Keys.HasKey(1,6) and (Keys.ValueAt(1,6)=72),
        'Lane edit changed another property');
    finally
      Keys.Free;
    end;
    Check(TestLine.Tracks[0].Channel.HasKey(0) and not TestLine.Tracks[0].Channel.HasKey(6),
      'Lane edit changed base keys');
    Lanes.OnEdit(Lanes,0,9,9,4);
    Press(Editor,'Apply');
    Keys := TMotionProperties.Create(TestLine.Tracks[0].PropertyKeys);
    try
      Check((Keys.Count(0)=2) and not Keys.HasKey(0,9),'Lane deletion failed');
    finally
      Keys.Free;
    end;
    Lanes.OnEdit(Lanes,0,6,6,0);
    Stage := Editor.FindComponent('MotionStage') as TPaintBox;
    Stage.Repaint;
    Stage.OnMouseDown(Stage,mbLeft,[ssLeft],8,8);
    Stage.OnMouseMove(Stage,[ssLeft],28,8);
    Stage.OnMouseUp(Stage,mbLeft,[],28,8);
    Press(Editor,'Apply');
    Check((TestLine.Tracks[0].SamplePose(6).X>48) and
      (TestLine.Tracks[0].SamplePose(6).Y=72) and
      not TestLine.Tracks[0].Channel.HasKey(6),'Stage must edit the active X lane only');
  finally
    Host.Free;
  end;
end;

procedure TestHandles(Line: TMotionTimeline);
var
  Host, Editor: Vcl.Forms.TForm;
  TestLine: TMotionTimeline;
  Stage: TPaintBox;
  Z: Double;
  Left, Top, Knob, Stem: Integer;
  P: TMotionPose;
  procedure DragGrip(X,Y,DX,DY: Integer);
  begin
    Stage.Repaint;
    Stage.OnMouseDown(Stage,mbLeft,[ssLeft],X,Y);
    Stage.OnMouseMove(Stage,[ssLeft,ssShift],X+DX,Y+DY);
    Stage.OnMouseUp(Stage,mbLeft,[],X+DX,Y+DY);
    Press(Editor,'Apply');
    P := TestLine.Tracks[0].Channel.Sample(0);
  end;
begin
  Host := Vcl.Forms.TForm.CreateNew(nil);
  try
    TestLine := TMotionTimeline.Create(Host);
    TestLine.Tracks.Assign(Line.Tracks);
    Host.ClientWidth := 1100;
    Host.ClientHeight := 720;
    Host.Show;
    Editor := CreateMotionPanel(Host,TestLine,nil);
    Stage := Editor.FindComponent('MotionStage') as TPaintBox;
    Z := Min((Stage.Width-32)/640,(Stage.Height-32)/360);
    Left := (Stage.Width-Round(640*Z)) div 2;
    Top := (Stage.Height-Round(360*Z)) div 2;
    Stage.Repaint;
    Stage.OnMouseDown(Stage,mbLeft,[ssLeft,ssCtrl],Left+Round(72*Z),Top+Round(56*Z));
    Stage.OnMouseMove(Stage,[ssLeft,ssCtrl],Left+Round(84*Z),Top+Round(44*Z));
    Stage.OnMouseUp(Stage,mbLeft,[],Left+Round(84*Z),Top+Round(44*Z));
    Check(not TestLine.Tracks[0].OverridePivot,'Draft pivot leaked before Apply');
    Press(Editor,'Undo');
    Press(Editor,'Redo');
    Press(Editor,'Apply');
    Check(TestLine.Tracks[0].OverridePivot and
      (Abs(TestLine.Tracks[0].PivotX-0.75)<0.05) and
      (Abs(TestLine.Tracks[0].PivotY-0.25)<0.05) and
      (TestLine.Tracks[0].Channel.Sample(0).X=48),'Pivot drag or history');
    TestLine.Tracks.Assign(Line.Tracks);
    Press(Editor,'Revert');
    DragGrip(Left+Round(96*Z),Top+Round(80*Z),20,10);
    Check((P.ScaleX>1) and (Abs(P.ScaleX-P.ScaleY)<0.001) and
      (Abs(P.X-48)<0.001) and (Abs(P.Y-32)<0.001),'Proportional corner drag');
    TestLine.Tracks.Assign(Line.Tracks);
    Press(Editor,'Revert');
    Stem := Max(4,MulDiv(4,Editor.CurrentPPI,96));
    Knob := Top+Round(32*Z)-5*Stem;
    if Knob<Stem then Knob := Top+Round(80*Z)+5*Stem;
    DragGrip(Left+Round(72*Z),Knob,48,0);
    Check((Abs(P.Angle)>=15) and (Round(P.Angle) mod 15=0),'Rotation snap');
  finally
    Host.Free;
  end;
end;

procedure TDriver.Run(Line: TMotionTimeline);
var
  A: TMotionChannel;
begin
  if not FindCmdLineSwitch('screens',True) then
  begin
    TestLanes(Line);
    TestHandles(Line);
  end;
  Timer := Vcl.ExtCtrls.TTimer.Create(nil);
  try
    Timer.Enabled := False;
    Timer.Interval := 250;
    Timer.OnTimer := Drive;
    Timer.Enabled := True;
    Check(not EditMotionTimeline(Line), 'Cancel committed');
    Check(Failure = '', Failure);
    if FindCmdLineSwitch('screens',True) then Exit;
    Check((Line.FrameCount = 120) and (Line.Tracks.Count = 2), 'Cancel mutated source');
    Pass := 1;
    Timer.Enabled := True;
    if not EditMotionTimeline(Line) then
      raise Exception.Create('Apply failed: ' + Failure);
    Check(Line.FrameCount = 120, 'Locked edit changed duration');
    A := Line.Tracks[0].Channel;
    Check((A[0].Pose.X=56) and (A[0].Pose.Y=32),'Graph did not isolate X');
    Check(A.HasKey(12) and not A.HasKey(10), 'Drag and redo');
    Check((A.Sample(12).X > 48) and (A.Sample(12).Y > 32), 'Stage drag');
    Check(A.HasKey(15) and not A.Sample(15).Visible, 'Blank key');
    Check((A[0].Ease = meCustom) and (Abs(A[0].Curve.X2 - 0.58) < 0.001), 'Custom ease');
    Check(A[0].Curved and (A[0].BendY > 0), 'Motion path undo');
    Check(Line.Tracks[1].Channel.HasKey(Line.FPS-1) and
      (Line.Tracks[1].Channel.Sample(0).Opacity = 0), 'Fade preset');
    TestEmbedded(Line);
    Writeln('PASS MotionHarness');
  finally
    Timer.Free;
  end;
end;

procedure Main;
var
  Owner: TComponent;
  Line: TMotionTimeline;
  Child, SymbolLine: TMotionTimeline;
  Ball, Satellite: TCircle;
  FloorLine: TRectangle;
  Track: TMotionTrack;
  Driver: TDriver;
  Host: Vcl.Forms.TForm;
begin
  Vcl.Forms.Application.Initialize;
  Owner := TComponent.Create(nil);
  try
    Ball := TCircle.Create(Owner);
    Ball.Name := 'Ball';
    Ball.SetBounds(48,32,48,48);
    FloorLine := TRectangle.Create(Owner);
    FloorLine.Name := 'Ground';
    FloorLine.SetBounds(32,300,576,2);
    Line := TMotionTimeline.Create(Owner);
    Line.Name := 'Harness';
    Line.FrameLabels.Add('Contact=30');
    Track := Line.Tracks.Bind(Ball);
    Track.Channel.Put(0,Track.Capture,meIn);
    Track.Channel.Put(30,TMotionPose.AtXY(296,252),meOut);
    Track.Channel.Put(60,TMotionPose.AtXY(544,32),meIn);
    Track.Channel.Put(90,TMotionPose.AtXY(296,252),meOut);
    Track.Channel.Put(119,Track.Capture,meHold);
    Track.Folder := 'Scene/Foreground';
    Line.Tracks.Bind(FloorLine).Folder := 'Scene/Foreground';
    Satellite := TCircle.Create(Owner);
    Satellite.Name := 'Satellite';
    Satellite.SetBounds(64,160,20,20);
    Child := TMotionTimeline.Create(Owner);
    Child.Name := 'Orbit';
    Child.FrameCount := 40;
    Child.ParentStart := 10;
    Track := Child.Tracks.Bind(Satellite);
    Track.TrackName := 'Glide';
    Track.Channel.Put(0,Track.Capture,meIn);
    Track.Channel.Put(20,TMotionPose.AtXY(500,160),meOut);
    Track.Channel.Put(39,Track.Capture,meHold);
    Child.ParentTimeline := Line;
    SymbolLine := TMotionTimeline.Create(Owner);
    SymbolLine.Name := 'BouncePair';
    SymbolLine.Tracks.Assign(Line.Tracks);
    SymbolLine.Tracks[0].Target := nil;
    SymbolLine.Tracks[1].Target := nil;
    SymbolLine.Tracks[0].TrackName := 'Actor';
    SymbolLine.Tracks[1].TrackName := 'Base';
    SymbolLine.Tracks[0].Channel.Put(30,TMotionPose.AtXY(180,140),meOut);
    SymbolLine.Tracks[1].Channel.Put(30,TMotionPose.AtXY(32,210),meOut);
    if FindCmdLineSwitch('screens',True) then
      Line.Tracks[0].PropertyKeys :=
        '0:0:48;0:24:320;0:48:544;1:0:32;1:12:220;1:24:32;1:36:220;1:48:32;' +
        '2:0:1;2:12:1.4;2:24:1;3:0:1;3:12:0.7;3:24:1;' +
        '4:0:0;4:32:180;4:48:360;5:0:1;5:18:0.4;5:42:1';
    if FindCmdLineSwitch('test',True) or FindCmdLineSwitch('screens',True) then
    begin
      Driver := TDriver.Create;
      try
        Driver.Run(Line);
      finally
        Driver.Free;
      end;
    end
    else if FindCmdLineSwitch('dock', True) then
    begin
      Host := Vcl.Forms.TForm.CreateNew(nil);
      try
        Host.Caption := 'Embedded motion editor / disposable sample';
        Host.ClientWidth := 1060;
        Host.ClientHeight := 640;
        Host.Constraints.MinWidth := 1024;
        Host.Constraints.MinHeight := 560;
        Host.Position := poScreenCenter;
        CreateMotionPanel(Host, Line, nil);
        Host.ShowModal;
      finally
        Host.Free;
      end;
    end
    else if EditMotionTimeline(Line) then
      Writeln('Applied to the in-memory sample');
  finally
    Owner.Free;
  end;
end;

begin
  try
    Main;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
