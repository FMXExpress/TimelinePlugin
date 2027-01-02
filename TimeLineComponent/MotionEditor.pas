unit MotionEditor;

interface

uses System.Classes, Vcl.Forms, Vcl.Controls, MotionTimeline;

function CreateMotionPanel(Host: TWinControl; Line: TMotionTimeline;
  OnApply: TNotifyEvent): TForm;
procedure SelectMotionTarget(Panel: TForm; Target: TMotionTarget);
function MotionPanelDirty(Panel: TForm): Boolean;

function EditMotionTimeline(Line: TMotionTimeline): Boolean;

implementation

uses
  Winapi.Windows, System.Types, System.SysUtils, System.Math,
  System.Diagnostics, System.Generics.Collections, Vcl.Graphics, Vcl.Dialogs,
  Vcl.ExtCtrls, Vcl.StdCtrls, Vcl.Menus,
  MotionCore, MotionCurveEditor, MotionPreview, MotionPresets, MotionClips, MotionLibrary, MotionAudio, MotionExport, MotionGIF, MotionHTML, MotionGallery, MotionAVI, MotionGraph, MotionProperties, MotionSceneEditor, MotionLanes;

const
  LabelWidth = 148;
  RowHeight = 26;

  EaseNames: array[TMotionEase] of string =
    ('Hold', 'Linear', 'Ease in', 'Ease out', 'Ease in/out', 'Custom...');

type
  TPreviewAccess = class(TMotionTarget);

  TLinkItem = class(TMenuItem)
  public
    LineName, KeyName: string;
  end;

  TEditState = class
    Tracks: TMotionTracks;
    Wave: TBytes;
    Labels: TStringList;
    Duration, Row, Frame: Integer;
    constructor Create;
    destructor Destroy; override;
    function Clone: TEditState;
  end;

  THistory = TObjectList<TEditState>;

  TMotionWindow = class(TForm)
  private
    Doc: TEditState;
    Source: TMotionTimeline;
    Baseline: TBytes;
    AfterApply: TNotifyEvent;
    Dirty, Embedded: Boolean;
    Preview: TMotionPreview;
    AutoKey: TCheckBox;
    MonitorTimer: TTimer;
    LastTarget: TMotionTarget;
    LastPose: TMotionPose;
    LastFrame: Integer;
    LastChange: UInt64;
    UndoList, RedoList: THistory;
    Grid, Stage: TPaintBox;
    Lanes: TMotionLanes;
    TimelinePanel: TPanel;
    Scroll, Rows: TScrollBar;
    Targets, Easing: TComboBox;
    Status: TLabel;
    Onion, Solo: TCheckBox;
    Playback: TMotionRange;
    Limited: Boolean;
    RangeDrag: Integer;
    FrameMenu: TPopupMenu;
    LinkMenu, SymbolMenu, ParentMenu, GroupMenu: TMenuItem;
    Audio: TMotionAudio;

    Folded: TStringList;
    RowMap: TArray<Integer>;
    MapDirty: Boolean;
    Timer: TTimer;
    Clock: TStopwatch;
    FPS, StartFrame: Integer;
    Drag, Scrub, SavedDrag: Boolean;
    Origin: TPoint;
    Cell: Integer;
    KeyArea: TRect; // half-open frame / track bounds
    Clip, Pending: TMotionBlock;
    CopyDrag, Selecting, ValidDrop: Boolean;
    GrabFrame, DropFrame: Integer;


    StartPose: TMotionPose;
    HandlePoints: array[0..4] of TPoint;
    HandlesVisible: Boolean;
    ActiveHandle, GripSize: Integer;
    Pivot, DragPivot: TPoint;
    StartPivotX, StartPivotY: Double;
    PreviousAngle, DragAngle: Double;
    PathMode: TCheckBox;
    PathKey: TMotionKey;
    Presets: TComboBox;
    SpanLength: TEdit;
    Zoom: Double;
    FitLeft, FitTop, FitWidth, FitHeight: Double;
    function StageHandle(X, Y: Integer): Integer;
    procedure TransformPose(var Pose: TMotionPose; X,Y: Integer; Proportional: Boolean);
    function PathIndex: Integer;
    procedure InsertPreset;

    function Channels(First, N: Integer): TMotionChannels;
    function TrackAt(Y: Integer): Integer;
    procedure BuildRows;
    procedure FolderAction(ID: Integer; const Path: string = '');
    procedure ParentAction(Sender: TObject);
    procedure LinkSymbol(Sender: TObject);
    procedure RestoreAudio;
    procedure AnimationAction(ID: Integer);
    procedure MediaAction(ID: Integer);
    procedure StopPlayback;
    procedure PopulateLinks(Sender: TObject);
    procedure LinkTrack(Sender: TObject);
    procedure ClipAction(ID: Integer);
    procedure SingleCell;
    procedure BindLanes;
    procedure EditLane(Sender: TObject; Field,FromFrame,ToFrame,Action: Integer);
    procedure StorePose(const P: TMotionPose);
    procedure EditKeys(ID: Integer);
    procedure DropKeys;
    function Editable(First, N: Integer): Boolean;
    procedure CustomEase;
    function Selected: TMotionTrack;
    function CurrentEase: TMotionEase;
    procedure SaveStep;
    procedure Restore(FromList, ToList: THistory);
    procedure RefreshView;
    procedure PreviewOptions(Sender: TObject);
    procedure UpdatePreview;
    procedure ActionClick(Sender: TObject);
    procedure ChangeEase(Sender: TObject);
    procedure HandleKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure PaintGrid(Sender: TObject);
    procedure PaintStage(Sender: TObject);
    procedure Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure MovePointer(Sender: TObject; Shift: TShiftState; X,Y: Integer);
    procedure Up(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure RefreshPaint(Sender: TObject);
    procedure Tick(Sender: TObject);
    procedure Setup(Line: TMotionTimeline);
    procedure Reload;
    procedure SyncTargets(Sender: TObject);
    procedure Monitor(Sender: TObject);
    procedure RecordPose;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
  end;

constructor TEditState.Create;
begin
  inherited;
  Tracks := TMotionTracks.Create(nil);
  Labels := TStringList.Create;
end;

destructor TEditState.Destroy;
begin
  Labels.Free;
  Tracks.Free;
  inherited;
end;

function TEditState.Clone: TEditState;
begin
  Result := TEditState.Create;
  Result.Tracks.Assign(Tracks);
  Result.Labels.Assign(Labels);
  Result.Wave := Wave; // Immutable buffer shared by undo states
  Result.Duration := Duration;
  Result.Row := Row;
  Result.Frame := Frame;
end;

destructor TMotionWindow.Destroy;
begin
  FreeAndNil(Audio);
  if Assigned(Timer) then Timer.Enabled := False;
  if Assigned(MonitorTimer) then MonitorTimer.Enabled := False;
  Source := nil;
  FreeAndNil(Preview);
  Folded.Free;
  Pending.Free;
  Clip.Free;
  Doc.Free;
  UndoList.Free;
  RedoList.Free;
  inherited;
end;

// Compare the authored tracks before replacing them. Object Inspector edits
// made while the nonmodal draft was open must never be silently overwritten.
function TrackData(Line: TMotionTimeline): TBytes;
var
  S: TMemoryStream;
  W: TWriter;
  I: Integer;
  T: TMotionTrack;
begin
  S := TMemoryStream.Create;
  try
    W := TWriter.Create(S,4096);
    try
      W.WriteInteger(Line.FrameCount);
      W.WriteInteger(Line.WaveRevision);
      W.WriteString(Line.FrameLabels.Text);
      for I := 0 to Line.Tracks.Count - 1 do
      begin
        T := Line.Tracks[I];
        W.WriteString(IntToHex(NativeUInt(T.Target),SizeOf(Pointer)*2));
        W.WriteString(T.TrackName);
        W.WriteString(T.Folder);
        W.WriteString(T.PropertyKeys);
        W.WriteString(T.Morph);
        W.WriteString(IntToHex(NativeUInt(T.SourceTimeline),SizeOf(Pointer)*2));
        W.WriteString(T.SourceTrackName);
        W.WriteBoolean(T.OverridePivot);
        W.WriteFloat(T.PivotX);
        W.WriteFloat(T.PivotY);
        W.WriteBoolean(T.Guide);
        W.WriteBoolean(T.Mask);
        W.WriteBoolean(T.Hidden);
        W.WriteBoolean(T.Locked);
        T.Channel.WriteKeys(W);
      end;
    finally
      W.Free;
    end;
    SetLength(Result,S.Size);
    Move(S.Memory^, Result[0], S.Size);
  finally
    S.Free;
  end;
end;

procedure TMotionWindow.SyncTargets(Sender: TObject);
var
  I: Integer;
  C: TComponent;
  Old: TObject;
begin
  if (Source = nil) or (Source.Owner = nil) then Exit;
  Old := nil;
  if Targets.ItemIndex >= 0 then Old := Targets.Items.Objects[Targets.ItemIndex];
  Targets.Items.BeginUpdate;
  try
    Targets.Clear;
    for I := 0 to Source.Owner.ComponentCount - 1 do
    begin
      C := Source.Owner.Components[I];
      if (C is TMotionTarget) and (C.Name <> '') then
      begin
        Targets.Items.AddObject(C.Name, C);
        C.FreeNotification(Self);
      end;
    end;
    if Targets.Items.Count > 0 then Targets.ItemIndex := Max(0,Targets.Items.IndexOfObject(Old));
    for I := 0 to Doc.Tracks.Count - 1 do
      if Assigned(Doc.Tracks[I].Target) then Doc.Tracks[I].Target.FreeNotification(Self);
  finally
    Targets.Items.EndUpdate;
  end;
end;

procedure TMotionWindow.Notification(AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
  State: TEditState;
  procedure Detach(D: TEditState);
  var J: Integer;
  begin
    for J := 0 to D.Tracks.Count - 1 do
      if D.Tracks[J].Target = AComponent then D.Tracks[J].Target := nil;
  end;
begin
  inherited;
  if (Operation <> opRemove) or (Source = nil) then Exit;
  if AComponent = Source then
  begin
    Source := nil;
    StopPlayback;
    if Assigned(MonitorTimer) then MonitorTimer.Enabled := False;
    Enabled := False;
    FreeAndNil(Preview);
    Hide;
    Exit;
  end;
  if not (AComponent is TMotionTarget) then Exit;
  if LastTarget = AComponent then LastTarget := nil;
  I := Targets.Items.IndexOfObject(AComponent);
  if I >= 0 then Targets.Items.Delete(I);
  Detach(Doc);
  for State in UndoList do Detach(State);
  for State in RedoList do Detach(State);
  FitWidth := 0;
  RefreshPaint(nil);
end;

procedure TMotionWindow.Reload;
begin
  StopPlayback;
  FreeAndNil(Pending);
  Drag := False;
  Scrub := False;
  UndoList.Clear;
  RedoList.Clear;
  Folded.Clear;
  MapDirty := True;
  Doc.Tracks.Assign(Source.Tracks);
  Doc.Labels.Assign(Source.FrameLabels);
  Doc.Duration := Source.FrameCount;
  Doc.Wave := Source.WaveBytes;
  RestoreAudio;
  Limited := False;
  FPS := Source.FPS;
  Doc.Row := 0;
  Doc.Frame := 0;
  SingleCell;
  LastTarget := nil;
  FitWidth := 0;
  SyncTargets(nil);
  Baseline := TrackData(Source);
  Dirty := False;
  RefreshView;
end;

procedure TMotionWindow.StorePose(const P: TMotionPose);
var
  T: TMotionTrack;
  Keys: TMotionProperties;
  Base, Previous: TMotionPose;
  UpdateBase: Boolean;
  procedure SetValue(Field: Integer; OldValue,NewValue: Single; var BaseValue: Single);
  begin
    if OldValue=NewValue then Exit;
    if Keys.Count(Field)>0 then Keys.Put(Field,Doc.Frame,NewValue)
    else
    begin
      BaseValue := NewValue;
      UpdateBase := True;
    end;
  end;
begin
  T := Selected;
  if T.PropertyKeys='' then
  begin
    T.Channel.Put(Doc.Frame,P,CurrentEase);
    Exit;
  end;
  Base := T.Channel.Sample(Doc.Frame);
  Previous := T.SamplePose(Doc.Frame);
  UpdateBase := Base.Visible<>P.Visible;
  Base.Visible := P.Visible;
  Keys := TMotionProperties.Create(T.PropertyKeys);
  try
    SetValue(0,Previous.X,P.X,Base.X);
    SetValue(1,Previous.Y,P.Y,Base.Y);
    SetValue(2,Previous.ScaleX,P.ScaleX,Base.ScaleX);
    SetValue(3,Previous.ScaleY,P.ScaleY,Base.ScaleY);
    SetValue(4,Previous.Angle,P.Angle,Base.Angle);
    SetValue(5,Previous.Opacity,P.Opacity,Base.Opacity);
    if UpdateBase then T.Channel.Put(Doc.Frame,Base,CurrentEase);
    T.PropertyKeys := Keys.Encode;
  finally
    Keys.Free;
  end;
end;

procedure TMotionWindow.RecordPose;
begin
  if (Selected = nil) or (Selected.Target = nil) or not Editable(Doc.Row,1) then Exit;
  SaveStep;
  StorePose(Selected.Capture);
  LastTarget := nil;
  RefreshView;
end;

procedure TMotionWindow.Monitor(Sender: TObject);
var
  P: TMotionPose;
begin
  if not Showing or not AutoKey.Checked or Timer.Enabled or Drag or Scrub or
    Assigned(Pending) or (Selected = nil) or Selected.Locked or Assigned(Selected.SourceTimeline) or Selected.Hidden or
    (Selected.Target = nil) then
  begin
    LastTarget := nil;
    Exit;
  end;
  P := Selected.Capture;
  if (LastTarget <> Selected.Target) or (LastFrame <> Doc.Frame) then
  begin
    LastTarget := Selected.Target;
    LastPose := P;
    LastFrame := Doc.Frame;
    LastChange := 0;
    Exit;
  end;
  if (P.X = LastPose.X) and (P.Y = LastPose.Y) and (P.Angle = LastPose.Angle)
    and (P.ScaleX = LastPose.ScaleX) and (P.ScaleY = LastPose.ScaleY)
    and (P.Visible = LastPose.Visible) and (P.Opacity = LastPose.Opacity) then Exit;
  if (LastChange = 0) or (GetTickCount64 - LastChange > 500) then SaveStep;
  LastChange := GetTickCount64;
  LastPose := P;
  FitWidth := 0;
  StorePose(P);
  RefreshView;
end;

procedure TMotionWindow.Setup(Line: TMotionTimeline);
var
  E: TMotionEase;
  Kind: TMotionPreset;
  Bar, Footer, Panel: TPanel;
  function Strip(Where: TAlign; H: Integer): TPanel;
  begin
    Result := TPanel.Create(Self);
    Result.Parent := Self;
    Result.Align := Where;
    Result.Height := H;
    Result.BevelOuter := bvNone;
  end;
  procedure Button(Host: TPanel; X,W,ID: Integer; const Title: string; Modal: Integer = 0);
  var
    B: TButton;
  begin
    B := TButton.Create(Self);
    B.Parent := Host;
    B.SetBounds(X, 6, W, 27);
    B.Caption := Title;
    B.Tag := ID;
    B.ModalResult := Modal;
    if Modal = 0 then B.OnClick := ActionClick;
    B.Cancel := Modal = mrCancel;
  end;
  procedure Command(const Caption: string; ID: Integer);
  var
    Item: TMenuItem;
  begin
    Item := TMenuItem.Create(FrameMenu);
    Item.Caption := Caption;
    Item.Tag := ID;
    if ID <> 0 then Item.OnClick := ActionClick;
    if Assigned(GroupMenu) then GroupMenu.Add(Item)
    else FrameMenu.Items.Add(Item);
  end;
  function Group(const Title: string): TMenuItem;
  begin
    Result := TMenuItem.Create(FrameMenu);
    Result.Caption := Title;
    FrameMenu.Items.Add(Result);
  end;
  function Surface(Host: TWinControl; Draw: TNotifyEvent): TPaintBox;
  begin
    Result := TPaintBox.Create(Self);
    Result.Parent := Host;
    Result.Align := alClient;
    Result.OnPaint := Draw;
    Result.OnMouseDown := Down;
    Result.OnMouseMove := MovePointer;
    Result.OnMouseUp := Up;
  end;
begin
  Source := Line;
  Source.FreeNotification(Self);
  Folded := TStringList.Create;
  Folded.Sorted := True;
  Folded.Duplicates := dupIgnore;
  MapDirty := True;
  Cell := 16;
  Doc := TEditState.Create;
  Doc.Tracks.Assign(Line.Tracks);
  Doc.Labels.Assign(Line.FrameLabels);
  Doc.Duration := Line.FrameCount;
  Doc.Wave := Line.WaveBytes;
  RestoreAudio;
  FPS := Line.FPS;
  SingleCell;
  UndoList := THistory.Create(True);
  RedoList := THistory.Create(True);
  Caption := Line.Name + '  /  Motion timeline';
  Position := poScreenCenter;
  ClientWidth := 1000;
  ClientHeight := 610;
  Constraints.MinWidth := 985;
  Constraints.MinHeight := 490;
  DoubleBuffered := True;
  KeyPreview := True;
  OnKeyDown := HandleKey;
  Bar := Strip(alTop, 40);
  Targets := TComboBox.Create(Self);
  Targets.Parent := Bar;
  Targets.Style := csDropDownList;
  Targets.SetBounds(8, 8, 150, 25);
  Targets.OnDropDown := SyncTargets;
  SyncTargets(nil);
  Button(Bar,164,72,1,'+ Track');
  Button(Bar,240,78,2,'F5 Extend');
  Button(Bar,322,68,3,'F6 Key');
  Button(Bar,394,76,4,'F7 Blank');
  Button(Bar,474,76,5,'Clear keys');
  Easing := TComboBox.Create(Self);
  Easing.Parent := Bar;
  Easing.Style := csDropDownList;
  Easing.SetBounds(556,8,105,25);
  for E := Low(TMotionEase) to High(TMotionEase) do Easing.Items.Add(EaseNames[E]);
  Easing.OnChange := ChangeEase;
  Button(Bar,668,62,6,'Undo');
  Button(Bar,734,62,7,'Redo');
  Button(Bar,800,72,8,'Play / II');
  Button(Bar,876,88,9,'Drop track');
  Bar := Strip(alTop, 40);
  Bar.Top := 40;
  Button(Bar,8,110,17,'Rename track');
  Button(Bar,122,86,18,'Lock / free');
  Button(Bar,212,94,19,'Hide / show');
  Button(Bar,310,84,20,'Move up');
  Button(Bar,398,88,21,'Move down');
  Button(Bar,490,110,22,'Edit curve...');
  Button(Bar,605,115,23,'FMX preview');
  Button(Bar,725,115,24,'Capture pose');
  if Embedded then
  begin
    AutoKey := TCheckBox.Create(Self);
    AutoKey.Parent := Bar;
    AutoKey.SetBounds(850,9,105,23);
    AutoKey.Name := 'AutoKey';
    AutoKey.Caption := 'Auto key';
    AutoKey.OnClick := Monitor;
  end;
  Bar := Strip(alTop, 38);
  Bar.Top := 80;
  Presets := TComboBox.Create(Self);
  Presets.Parent := Bar;
  Presets.Style := csDropDownList;
  Presets.SetBounds(8,8,140,25);
  for Kind := Low(TMotionPreset) to High(TMotionPreset) do
    Presets.Items.Add(PresetNames[Kind]);
  Presets.ItemIndex := 0;
  SpanLength := TEdit.Create(Self);
  SpanLength.Parent := Bar;
  SpanLength.NumbersOnly := True;
  SpanLength.Text := IntToStr(Max(4,FPS));
  SpanLength.SetBounds(154,8,58,25);
  SpanLength.ShowHint := True;
  SpanLength.Hint := 'Preset length in frames, including both endpoints';
  Button(Bar,218,142,27,'Apply preset (frames)');
  PathMode := TCheckBox.Create(Self);
  PathMode.Name := 'PathMode';
  PathMode.Parent := Bar;
  PathMode.SetBounds(386,8,148,24);
  PathMode.Caption := 'Drag motion path';
  PathMode.OnClick := RefreshPaint;
  Button(Bar,540,105,28,'Straighten');
  Button(Bar,653,66,29,'Mark in');
  Button(Bar,722,72,30,'Mark out');
  Button(Bar,797,81,31,'Full range');
  Solo := TCheckBox.Create(Self);
  Solo.Parent := Bar;
  Solo.Name := 'SoloTrack';
  Solo.SetBounds(885,8,90,24);
  Solo.Caption := 'Solo track';
  Solo.OnClick := PreviewOptions;
  Footer := Strip(alBottom, 40);
  Status := TLabel.Create(Self);
  Status.Parent := Footer;
  Status.AutoSize := False;
  Status.SetBounds(10,12,364,20);
  Button(Footer,380,72,68,'Lanes');
  Onion := TCheckBox.Create(Self);
  Onion.Parent := Footer;
  Onion.SetBounds(550,9,130,23);
  Onion.Caption := 'Onion skin';
  Onion.Name := 'OnionSkin';
  Onion.OnClick := PreviewOptions;
  Button(Footer,680,88,10,'Edit pose');
  if Embedded then
  begin
    Button(Footer,776,88,26,'Revert');
    Button(Footer,870,92,25,'Apply');
    Baseline := TrackData(Line);
    MonitorTimer := TTimer.Create(Self);
    MonitorTimer.Name := 'RecordTimer';
    MonitorTimer.Interval := 125;
    MonitorTimer.OnTimer := Monitor;
  end
  else
  begin
    Button(Footer,776,88,0,'Cancel',mrCancel);
    Button(Footer,870,92,0,'Apply',mrOk);
  end;
  Button(Footer,458,38,15,'-');
  Button(Footer,500,38,16,'+');
  Panel := Strip(alBottom, 212);
  Panel.Top := Footer.Top - Panel.Height;
  Scroll := TScrollBar.Create(Self);
  Scroll.Parent := Panel;
  Scroll.Align := alBottom;
  Scroll.LargeChange := 20;
  Rows := TScrollBar.Create(Self);
  Rows.Parent := Panel;
  Rows.Kind := sbVertical;
  Rows.Align := alRight;
  TimelinePanel := Panel;
  Lanes := TMotionLanes.Create(Self);
  Lanes.Name := 'PropertyLanes';
  Lanes.Visible := False;
  Lanes.Parent := Panel;
  Lanes.Align := alBottom;
  Lanes.Height := 132;
  Lanes.Top := 1;
  Lanes.OnEdit := EditLane;
  Grid := Surface(Panel, PaintGrid);
  Stage := Surface(Self, PaintStage);
  FrameMenu := TPopupMenu.Create(Self);
  Command('Extend frame (F5)',2);
  Command('Insert key (F6)',3);
  Command('Blank key (F7)',4);
  Command('Clear keys',5);
  Command('-',0);
  Command('Cut keys',12);
  Command('Copy keys',11);
  Command('Paste keys',13);
  Command('-',0);
  Command('Edit pose...',10);
  Command('Property graph...',62);
  Command('Independent property keys...',65);
  Command('Polygon tween...',66);
  Command('Manage scenes...',67);
  Command('Set track pivot...',63);
  Command('Use control pivot',64);
  Command('Edit easing...',22);
  Command('Straighten path',28);
  Command('-',0);
  Command('Loop selection',32);
  Command('Mark in',29);
  Command('Mark out',30);
  Command('Full range',31);
  Command('-',0);
  GroupMenu := Group('Animation clips');
  Command('Save animation clip...',40);
  Command('Insert from library...',41);
  GroupMenu := nil;
  Command('Browse motion symbols...',58);
  LinkMenu := TMenuItem.Create(FrameMenu);
  LinkMenu.Caption := 'Link motion from';
  FrameMenu.Items.Add(LinkMenu);
  SymbolMenu := Group('Link symbol from');
  LinkMenu.Tag := 54;
  SymbolMenu.Tag := 55;
  FrameMenu.OnPopup := PopulateLinks;
  Command('Make independent (copy linked keys)',47);
  Command('Unlink (restore local keys)',48);
  Command('-',0);
  GroupMenu := Group('Layers and folders');
  Command('Toggle guide layer',49);
  Command('Toggle mask layer',50);
  Command('-',0);
  Command('Assign selection to folder...',42);
  Command('Collapse / expand folder',43);
  Command('Lock / unlock folder',44);
  Command('Hide / show folder',45);
  Command('Expand all folders',46);
  ParentMenu := TMenuItem.Create(FrameMenu);
  ParentMenu.Caption := 'Parent folders';
  GroupMenu.Add(ParentMenu);
  GroupMenu := Group('Audio and publishing');
  Command('Embed WAV in timeline...',51);
  Command('Trim, gain and fades...',59);
  Command('Mix WAV at playhead...',60);
  Command('Remove embedded WAV',52);
  Command('Publish animated SVG...',53);
  Command('Publish animated GIF...',56);
  Command('Publish AVI with audio...',61);
  Command('Publish HTML with audio...',57);
  GroupMenu := nil;
  Grid.PopupMenu := FrameMenu;
  Grid.Name := 'FrameGrid';
  Stage.Name := 'MotionStage';
  Stage.ShowHint := True;
  Stage.Hint := 'Drag to move. Drag a corner to resize or the round handle to rotate. Ctrl+drag to move the pivot.';
  Stage.ShowHint := True;
  Stage.Hint := 'Drag a square to resize or the round handle to rotate. Shift preserves proportions or snaps to 15 degrees.';
  Grid.ShowHint := True;
  Grid.Hint := 'Shift+drag selects keys. Drag a key to move, Ctrl+drag to copy. Ctrl+C/X/V edits key blocks.';
  Scroll.OnChange := RefreshPaint;
  Rows.OnChange := RefreshPaint;
  Timer := TTimer.Create(Self);
  StopPlayback;
  Timer.Interval := 15;
  Timer.OnTimer := Tick;
  RefreshView;
end;

function TMotionWindow.Selected: TMotionTrack;
begin
  if (Doc.Row >= 0) and (Doc.Row < Doc.Tracks.Count) then
    Result := Doc.Tracks[Doc.Row]
  else Result := nil;
end;

function TMotionWindow.CurrentEase: TMotionEase;
var
  I: Integer;
begin
  Result := meHold;
  if Selected = nil then Exit;
  I := Selected.EffectiveChannel.Find(Doc.Frame);
  if I >= 0 then Result := Selected.EffectiveChannel[I].Ease;
end;

function TMotionWindow.Channels(First, N: Integer): TMotionChannels;
var
  I: Integer;
begin
  Result := nil;
  if (First < 0) or (First + N > Doc.Tracks.Count) then Exit;
  SetLength(Result, N);
  for I := 0 to N - 1 do Result[I] := Doc.Tracks[First + I].EffectiveChannel;
end;

function TMotionWindow.TrackAt(Y: Integer): Integer;
var
  N: Integer;
begin
  if Y < RowHeight then Exit(-1);
  N := Rows.Position + Y div RowHeight - 1;
  if N >= Length(RowMap) then Exit(Doc.Tracks.Count);
  Result := RowMap[N];
end;

function InFolder(const Folder, Path: string): Boolean;
begin
  Result := SameText(Folder,Path) or SameText(Copy(Folder,1,Length(Path)+1),Path+'/');
end;

function FoldRoot(const Path: string; Folds: TStringList): string;
var
  I: Integer;
begin
  Result := '';
  if Folds.Count = 0 then Exit;
  for I := 1 to Length(Path) do
    if (Path[I] = '/') and (Folds.IndexOf(Copy(Path,1,I-1)) >= 0) then
      Exit(Copy(Path,1,I-1));
  if Folds.IndexOf(Path) >= 0 then Result := Path;
end;

procedure TMotionWindow.BuildRows;
var
  I, N: Integer;
  Name: string;
begin
  SetLength(RowMap,Doc.Tracks.Count);
  N := 0;
  for I := 0 to Doc.Tracks.Count - 1 do
  begin
    Name := FoldRoot(Doc.Tracks[I].Folder,Folded);
    if (I > 0) and (Name <> '') and InFolder(Doc.Tracks[I-1].Folder,Name) then Continue;
    RowMap[N] := I;
    Inc(N);
  end;
  SetLength(RowMap,N);
  MapDirty := False;
end;

procedure TMotionWindow.ParentAction(Sender: TObject);
begin
  StopPlayback;
  FolderAction(TLinkItem(Sender).Tag,TLinkItem(Sender).KeyName);
end;

procedure TMotionWindow.FolderAction(ID: Integer; const Path: string);
var
  Name: string;
  I, J: Integer;
  Value: Boolean;
begin
  if Selected = nil then Exit;
  Name := Selected.Folder;
  if Path <> '' then Name := Path
  else if (ID = 43) and (FoldRoot(Name,Folded) <> '') then Name := FoldRoot(Name,Folded);
  if ID = 46 then Folded.Clear
  else if ID = 42 then
  begin
    if (KeyArea.Height > 1) and (Folded.Count > 0) then Exit;
    for I := KeyArea.Top to KeyArea.Bottom-1 do
      if Doc.Tracks[I].Locked then Exit;
    if not InputQuery('Track folder','Path, e.g. Scene/Actors (empty removes membership)',Name) then Exit;
    Name := Trim(Name);
    if (Name <> '') and ((Name[1] = '/') or (Name[Length(Name)] = '/') or (Pos('//',Name) > 0)) then
    begin
      Status.Caption := 'Enter a folder name at every level.';
      Exit;
    end;
    SaveStep;
    Folded.Clear;
    for I := KeyArea.Top to KeyArea.Bottom - 1 do Doc.Tracks[I].Folder := Trim(Name);
  end
  else
  begin
    if Name = '' then
    begin
      Status.Caption := 'Assign tracks to a folder first.';
      Exit;
    end;
    if ID = 43 then
    begin
      J := Folded.IndexOf(Name);
      if J >= 0 then Folded.Delete(J)
      else
      begin
        Folded.Add(Name);
        while (Doc.Row > 0) and InFolder(Doc.Tracks[Doc.Row-1].Folder,Name) do
          Dec(Doc.Row);
      end;
    end
    else
    begin
      SaveStep;
      if ID = 44 then Value := not Selected.Locked else Value := not Selected.Hidden;
      for I := 0 to Doc.Tracks.Count - 1 do
        if InFolder(Doc.Tracks[I].Folder,Name) then
          if ID = 44 then Doc.Tracks[I].Locked := Value else Doc.Tracks[I].Hidden := Value;
    end;
  end;
  MapDirty := True;
  SingleCell;
  RefreshView;
end;

procedure TMotionWindow.PopulateLinks(Sender: TObject);
var
  I, J: Integer;
  L: TMotionTimeline;
  Item: TLinkItem;
  T: TMotionTrack;
  Path: string;
  procedure ParentCommand(ID: Integer; const Title: string);
  begin
    Item := TLinkItem.Create(ParentMenu);
    Item.KeyName := Path;
    Item.Tag := ID;
    Item.Caption := Title + StringReplace(Path,'&','&&',[rfReplaceAll]);
    Item.OnClick := ParentAction;
    ParentMenu.Add(Item);
  end;
begin
  ParentMenu.Clear;
  Path := '';
  if Selected <> nil then Path := Selected.Folder;
  while LastDelimiter('/',Path) > 0 do
  begin
    Path := Copy(Path,1,LastDelimiter('/',Path)-1);
    ParentCommand(43,'Fold / unfold ');
    ParentCommand(44,'Lock / unlock ');
    ParentCommand(45,'Hide / show ');
  end;
  ParentMenu.Enabled := ParentMenu.Count > 0;
  SymbolMenu.Clear;
  SymbolMenu.Enabled := False;
  LinkMenu.Clear;
  LinkMenu.Enabled := False;
  if (Selected = nil) or Selected.Locked or (Source = nil) or (Source.Owner = nil) then Exit;
  for I := 0 to Source.Owner.ComponentCount - 1 do
    if Source.Owner.Components[I] is TMotionTimeline then
    begin
      L := TMotionTimeline(Source.Owner.Components[I]);
      if (L = Source) or (L.Name = '') then Continue;
      if L.Tracks.Count > 1 then
      begin
        Item := TLinkItem.Create(SymbolMenu);
        Item.LineName := L.Name;
        Item.Caption := Format('%s (%d tracks)',[L.Name,L.Tracks.Count]);
        Item.OnClick := LinkSymbol;
        SymbolMenu.Add(Item);
      end;
      for J := 0 to L.Tracks.Count - 1 do
      begin
        T := L.Tracks[J];
        if (Trim(T.TrackName) = '') or (T.Channel.Count = 0) or Assigned(T.SourceTimeline) then Continue;
        Item := TLinkItem.Create(LinkMenu);
        Item.LineName := L.Name;
        Item.KeyName := Trim(T.TrackName);
        Item.Caption := L.Name + ' / ' + StringReplace(Item.KeyName,'&','&&',[rfReplaceAll]);
        Item.OnClick := LinkTrack;
        LinkMenu.Add(Item);
      end;
    end;
  LinkMenu.Enabled := LinkMenu.Count > 0;
  SymbolMenu.Enabled := SymbolMenu.Count > 0;
end;

procedure TMotionWindow.LinkSymbol(Sender: TObject);
var
  C: TComponent;
  L: TMotionTimeline;
  I, N: Integer;
  T, Probe: TMotionTrack;
begin
  StopPlayback;
  if (Source = nil) or (Source.Owner = nil) or (Selected = nil) then Exit;
  if Sender = nil then C := ChooseMotionSymbol(Source)
  else C := Source.Owner.FindComponent(TLinkItem(Sender).LineName);
  if not (C is TMotionTimeline) or (C = Source) then Exit;
  L := TMotionTimeline(C);
  N := L.Tracks.Count;
  if (N < 1) or not Editable(Doc.Row,N) then Exit;
  // Resolve every source before writing anything to the draft.
  Probe := TMotionTrack.Create(nil);
  try
    Probe.SourceTimeline := L;
    for I := 0 to N-1 do
    begin
      T := L.Tracks[I];
      Probe.SourceTrackName := T.TrackName;
      if Assigned(T.SourceTimeline) or (Probe.EffectiveChannel <> T.Channel) then
      begin
        Status.Caption := 'Give each symbol track a unique name and local keys.';
        Exit;
      end;
    end;
  finally
    Probe.Free;
  end;
  SaveStep;
  for I := 0 to N-1 do
  begin
    T := Doc.Tracks[Doc.Row+I];
    T.SourceTrackName := L.Tracks[I].TrackName;
    T.SourceTimeline := L;
  end;
  Doc.Duration := Max(Doc.Duration,L.FrameCount);
  KeyArea := Rect(0,Doc.Row,Doc.Duration,Doc.Row+N);
  RefreshView;
end;

procedure TMotionWindow.LinkTrack(Sender: TObject);
var
  Item: TLinkItem;
  C: TComponent;
  Probe: TMotionTrack;
begin
  StopPlayback;
  if (Selected = nil) or Selected.Locked or (Source = nil) or (Source.Owner = nil) then Exit;
  Item := TLinkItem(Sender);
  C := Source.Owner.FindComponent(Item.LineName);
  if not (C is TMotionTimeline) or (C = Source) then Exit;
  Probe := TMotionTrack.Create(nil);
  try
    Probe.SourceTimeline := TMotionTimeline(C);
    Probe.SourceTrackName := Item.KeyName;
    if Probe.EffectiveChannel = Probe.Channel then
    begin
      Status.Caption := 'Choose a unique source track name with keys.';
      Exit;
    end;
    SaveStep;
    Selected.SourceTimeline := Probe.SourceTimeline;
    Selected.SourceTrackName := Item.KeyName;
  finally
    Probe.Free;
  end;
  RefreshView;
end;

procedure TMotionWindow.ClipAction(ID: Integer);
var
  Name: string;
  A: TMotionChannel;
  Block: TMotionBlock;
  Dest, Temp: TMotionChannels;
  First, Last, Duration, NewLength: Integer;
begin
  if Selected = nil then Exit;
  try
    if ID = 40 then
    begin
      if KeyArea.Height <> 1 then
      begin
        Status.Caption := 'Select keys on one track to save a clip.';
        Exit;
      end;
      First := KeyArea.Left;
      Last := KeyArea.Right - 1;
      if KeyArea.Width = 1 then
      begin
        First := 0;
        Last := Doc.Duration - 1;
      end;
      if not NewMotionClip(Name) then Exit;
      SaveMotionClip(Name,Selected.EffectiveChannel,First,Last);
      Status.Caption := 'Saved ' + ExtractFileName(Name);
      Exit;
    end;
    if not Editable(Doc.Row,1) or not ChooseMotionClip(Name) then Exit;
    A := TMotionChannel.Create;
    try
      Duration := LoadMotionClip(Name,A);
      if Duration > MaxMotionFrames - Doc.Frame then
        raise ERangeError.Create('Clip extends beyond timeline limit');
      NewLength := Max(Doc.Duration,Doc.Frame + Duration);
      Dest := Channels(Doc.Row,1);
      SetLength(Temp,1);
      Temp[0] := A;
      Block := TMotionBlock.Create(Temp,0,Duration-1);
      try
        if not Block.CanPlace(Dest,Doc.Frame,NewLength) then
        begin
          Status.Caption := 'Clip blocked by existing keys. Choose an empty destination.';
          Exit;
        end;
        SaveStep;
        Block.Place(Dest,Doc.Frame,NewLength);
        Doc.Duration := NewLength;
        KeyArea := Rect(Doc.Frame,Doc.Row,Doc.Frame+Duration,Doc.Row+1);
        RefreshView;
      finally
        Block.Free;
      end;
    finally
      A.Free;
    end;
  except
    on E: Exception do MessageDlg(E.Message,mtError,[mbOK],0);
  end;
end;

procedure TMotionWindow.SingleCell;
begin
  KeyArea := Rect(Doc.Frame, Doc.Row, Doc.Frame + 1, Doc.Row + 1);
end;

function TMotionWindow.Editable(First, N: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (First < 0) or (First + N > Doc.Tracks.Count) then
  begin
    Status.Caption := 'Not enough destination tracks.';
    Exit;
  end;
  if (N > 1) and (Folded.Count > 0) then
  begin
    Status.Caption := 'Expand all folders before editing multiple rows.';
    Exit;
  end;
  for I := First to First + N - 1 do
    if Assigned(Doc.Tracks[I].SourceTimeline) then
    begin
      Status.Caption := 'Make the linked track independent before editing.';
      Exit;
    end
    else if Doc.Tracks[I].Locked then
    begin
      Status.Caption := 'Unlock the track before editing.';
      Exit;
    end;
  Result := True;
end;

procedure TMotionWindow.CustomEase;
var
  I: Integer;
  K: TMotionKey;
  Curve: TMotionCurve;
begin
  StopPlayback;
  if Selected = nil then Exit;
  Easing.ItemIndex := Ord(CurrentEase);
  if not Editable(Doc.Row, 1) then Exit;
  I := Selected.Channel.Find(Doc.Frame);
  if I < 0 then
  begin
    Status.Caption := 'Select a key or span first.';
    Exit;
  end;
  K := Selected.Channel[I];
  if K.Ease = meCustom then Curve := K.Curve else Curve := TMotionCurve.Standard;
  if not EditMotionCurve(Curve) then Exit;
  SaveStep;
  Selected.Channel.PutCustom(K.Frame, K.Pose, Curve);
  RefreshView;
end;

procedure TMotionWindow.EditKeys(ID: Integer);
var
  A: TMotionChannels;
  Ch: TMotionChannel;
  Block: TMotionBlock;
begin
  if Selected = nil then Exit;
  if (ID = 11) and (KeyArea.Height > 1) and (Folded.Count > 0) then Exit;
  if ID = 13 then
  begin
    if Clip = nil then Exit;
    if not Editable(Doc.Row, Clip.Height) then Exit;
    A := Channels(Doc.Row, Clip.Height);
    if not Clip.CanPlace(A, Doc.Frame, Doc.Duration) then
    begin
      Status.Caption := 'Paste blocked: occupied keys or insufficient space.';
      Exit;
    end;
    SaveStep;
    Clip.Place(A, Doc.Frame, Doc.Duration);
    KeyArea := Rect(Doc.Frame, Doc.Row, Doc.Frame + Clip.Width, Doc.Row + Clip.Height);
  end
  else
  begin
    A := Channels(KeyArea.Top, KeyArea.Height);
    if (ID <> 11) and not Editable(KeyArea.Top, KeyArea.Height) then Exit;
    Block := TMotionBlock.Create(A, KeyArea.Left, KeyArea.Right - 1);
    try
      if Block.Count = 0 then Exit;
      if ID in [11,12] then
      begin
        Clip.Free;
        Clip := Block;
        Block := nil;
      end;
      if ID in [5,12] then
      begin
        SaveStep;
        for Ch in A do Ch.DeleteRange(KeyArea.Left, KeyArea.Right - 1);
      end;
    finally
      Block.Free;
    end;
  end;
  RefreshView;
  if ID in [11,12] then Status.Caption := Format('%d keys on clipboard', [Clip.Count]);
end;

procedure TMotionWindow.DropKeys;
var
  Source, Delta: Integer;
  A: TMotionChannels;
begin
  Delta := DropFrame - KeyArea.Left;
  if (Delta = 0) or not ValidDrop then Exit;
  Source := KeyArea.Left;
  if CopyDrag then Source := -1;
  A := Channels(KeyArea.Top, KeyArea.Height);
  SaveStep;
  if Pending.Place(A, DropFrame, Doc.Duration, Source) then
  begin
    Inc(KeyArea.Left, Delta);
    Inc(KeyArea.Right, Delta);
    Doc.Frame := GrabFrame + Delta;
  end;
end;

procedure TMotionWindow.SaveStep;
begin
  StopPlayback;
  MapDirty := True;
  if not Drag then FitWidth := 0;
  Dirty := True;
  UndoList.Add(Doc.Clone);
  if UndoList.Count > 64 then UndoList.Delete(0);
  RedoList.Clear;
end;

procedure TMotionWindow.Restore(FromList, ToList: THistory);
begin
  if FromList.Count = 0 then Exit;
  FitWidth := 0;
  Dirty := True;
  ToList.Add(Doc);
  Doc := FromList.Extract(FromList.Last);
  if Pointer(Doc.Wave) <> Pointer(ToList.Last.Wave) then RestoreAudio;
  MapDirty := True;
  SingleCell;
end;

procedure TMotionWindow.BindLanes;
var
  Track: TMotionTrack;
begin
  if (Lanes=nil) or not Lanes.Visible then Exit;
  Track := Selected;
  if Track=nil then
    Lanes.Bind('',Scroll.Position,Cell,Doc.Frame,Doc.Duration,True)
  else
    Lanes.Bind(Track.EffectivePropertyKeys,Scroll.Position,Cell,Doc.Frame,Doc.Duration,
      Track.Locked or Assigned(Track.SourceTimeline) or (Track.Channel.Count=0));
end;

procedure TMotionWindow.EditLane(Sender: TObject; Field,FromFrame,ToFrame,Action: Integer);
const
  Names: array[0..5] of string = ('X','Y','Scale X','Scale Y','Angle','Opacity');
var
  Track: TMotionTrack;
  Keys: TMotionProperties;
  TextValue, Encoded: string;
  Value: Single;
  P: TMotionPose;
begin
  if Drag or Assigned(Pending) or not InRange(Field,0,5) or
    not InRange(ToFrame,0,Doc.Duration-1) or not InRange(FromFrame,0,Doc.Duration-1) then Exit;
  StopPlayback;
  Track := Selected;
  if Action<>0 then
  begin
    if (Track=nil) or not Editable(Doc.Row,1) or (Track.Channel.Count=0) then Exit;
    Keys := TMotionProperties.Create(Track.PropertyKeys);
    try
      case Action of
        1: begin
          P := Track.SamplePose(ToFrame);
          case Field of
            0: Value := P.X;
            1: Value := P.Y;
            2: Value := P.ScaleX;
            3: Value := P.ScaleY;
            4: Value := P.Angle;
          else Value := P.Opacity;
          end;
          TextValue := FloatToStr(Value);
          if not InputQuery(Format('Frame %d',[ToFrame+1]),Names[Field],TextValue) then Exit;
          if not TryStrToFloat(TextValue,Value) or IsNan(Value) or IsInfinite(Value) or
             ((Field=5) and not InRange(Value,0.0,1.0)) then
          begin
            Status.Caption := 'Enter a number. Opacity must be between 0 and 1.';
            Exit;
          end;
          Keys.Put(Field,ToFrame,Value);
        end;
        2,3: if not Keys.MoveKey(Field,FromFrame,ToFrame,Action=3) then
        begin
          Status.Caption := 'Drop onto an empty frame in the same property.';
          Exit;
        end;
        4: begin
          if not Keys.HasKey(Field,FromFrame) then Exit;
          Keys.Remove(Field,FromFrame);
        end;
      else Exit;
      end;
      Encoded := Keys.Encode;
      if Encoded<>Track.PropertyKeys then
      begin
        SaveStep;
        Track.PropertyKeys := Encoded;
      end;
    finally
      Keys.Free;
    end;
  end;
  Doc.Frame := ToFrame;
  SingleCell;
  RefreshView;
end;

procedure TMotionWindow.RefreshPaint(Sender: TObject);
begin
  BindLanes;
  Grid.Invalidate;
  Stage.Invalidate;
end;

procedure TMotionWindow.PreviewOptions(Sender: TObject);
begin
  if Assigned(Preview) and Preview.Visible then UpdatePreview;
  RefreshPaint(nil);
end;

procedure TMotionWindow.UpdatePreview;
var
  Row, Depth: Integer;
begin
  if Preview = nil then Exit;
  Row := -1;
  if Solo.Checked then Row := Doc.Row;
  Depth := 0;
  if Onion.Checked then Depth := 2;
  Preview.ShowFrame(Doc.Tracks, Doc.Frame, Row, Depth, Doc.Duration, Source);
end;

procedure TMotionWindow.RefreshView;
var
  N: Integer;
begin
  if Limited then Playback.Clamp(Doc.Duration) else Playback.Reset(Doc.Duration);
  Scroll.Max := Doc.Duration - 1;
  if MapDirty then BuildRows;
  Rows.Max := Max(0,Length(RowMap) - 1);
  N := Max(1, (Grid.Width - LabelWidth) div Cell);
  if (Doc.Frame < Scroll.Position) or (Doc.Frame >= Scroll.Position + N) then
    Scroll.Position := Max(0, Doc.Frame - N div 2);
  N := Doc.Row;
  if Folded.Count > 0 then
  begin
    if not TArray.BinarySearch<Integer>(RowMap,Doc.Row,N) then
    begin
      Folded.Clear;
      BuildRows;
      Rows.Max := Max(0,Length(RowMap)-1);
      N := Doc.Row;
    end;
  end;
  if (N < Rows.Position) or (N >= Rows.Position + Grid.Height div RowHeight - 1) then
    Rows.Position := N;
  Easing.Enabled := (Selected <> nil) and not Selected.Locked and (Selected.SourceTimeline = nil) and (Selected.Channel.Find(Doc.Frame) >= 0);
  Easing.ItemIndex := Ord(CurrentEase);
  Status.Caption := Format('Frame %d / %d     %d fps     %.2f s     Shift+drag selects keys',
    [Doc.Frame + 1, Doc.Duration, FPS, Doc.Frame / FPS]);
  if Limited then
    Status.Caption := Format('Frame %d / %d     %d fps     Loop %d - %d',
      [Doc.Frame+1,Doc.Duration,FPS,Playback.First+1,Playback.Last+1]);
  if Dirty and Embedded then Status.Caption := '* ' + Status.Caption;
  if Embedded and Assigned(AutoKey) and AutoKey.Checked and
    ((LastFrame <> Doc.Frame) or (Selected = nil) or (LastTarget <> Selected.Target)) then Monitor(nil);
  if Assigned(Preview) and Preview.Visible then UpdatePreview;
  RefreshPaint(nil);
end;

function TMotionWindow.PathIndex: Integer;
var
  A: TMotionChannel;
  I: Integer;
begin
  Result := -1;
  if (Selected = nil) or Selected.Hidden then Exit;
  A := Selected.EffectiveChannel;
  I := A.Find(Doc.Frame);
  if (I < 0) or (I+1 >= A.Count) then Exit;
  if A[I].Pose.Visible and A[I+1].Pose.Visible and
    (A[I+1].Frame < Doc.Duration) then Result := I;
end;

procedure TMotionWindow.InsertPreset;
var
  N, Last, I: Integer;
  A: TMotionChannel;
  P: TMotionPose;
begin
  if (Selected = nil) or not Editable(Doc.Row,1) then Exit;
  if not TryStrToInt(SpanLength.Text,N) or (N < 4) or (N > MaxMotionFrames - Doc.Frame) then
  begin
    Status.Caption := 'Choose at least 4 frames within the timeline limit.';
    Exit;
  end;
  A := Selected.Channel;
  Last := Doc.Frame + N - 1;
  I := A.Find(Doc.Frame);
  if (A.Find(Last) > I) or ((I >= 0) and (A[I].Frame = Doc.Frame) and
    (A[I].Curved or (A[I].Ease = meCustom))) then
  begin
    Status.Caption := 'Preset blocked. Choose a span without existing keys or curves.';
    Exit;
  end;
  P := A.Sample(Doc.Frame);
  if not P.Visible then P := Selected.Capture;
  P.Visible := True;
  SaveStep;
  ApplyPreset(A,P,TMotionPreset(Presets.ItemIndex),Doc.Frame,Last);
  Doc.Duration := Max(Doc.Duration,Last+1);
  KeyArea := Rect(Doc.Frame,Doc.Row,Last+1,Doc.Row+1);
  RefreshView;
end;

procedure TMotionWindow.AnimationAction(ID: Integer);
const
  Names: array[0..5] of string = ('X','Y','Scale X','Scale Y','Angle','Opacity');
var
  Work: TStringList;
  First, Last, I: Integer;
  T: TMotionTrack;
  Values, Prompts: TArray<string>;
  P: TMotionPose;
  V: array[0..5] of Single;
  Keys: TMotionProperties;
  Data: string;
begin
  try
    if ID=67 then
    begin
      Work := TStringList.Create;
      try
        Work.Assign(Doc.Labels);
        if not EditMotionScenes(Work,Doc.Duration,Doc.Frame,First,Last) then Exit;
        if Work.Text<>Doc.Labels.Text then
        begin
          SaveStep;
          Doc.Labels.Assign(Work);
        end;
        Playback.First := First;
        Playback.Last := Last;
        Limited := True;
        Doc.Frame := First;
        SingleCell;
      finally
        Work.Free;
      end;
    end
    else
    begin
      T := Selected;
      if (T=nil) or not Editable(Doc.Row,1) then Exit;
      if ID=65 then
      begin
        if T.Channel.Count=0 then
          raise EArgumentException.Create('Insert a visible pose first');
        Keys := TMotionProperties.Create(T.PropertyKeys);
        try
          P := T.SamplePose(Doc.Frame);
          V[0]:=P.X; V[1]:=P.Y; V[2]:=P.ScaleX; V[3]:=P.ScaleY;
          V[4]:=P.Angle; V[5]:=P.Opacity;
          SetLength(Values,6);
          SetLength(Prompts,6);
          for I := 0 to 5 do
          begin
            Prompts[I] := Names[I]+' ('+FloatToStrF(V[I],ffGeneral,6,0)+')';
            if Keys.HasKey(I,Doc.Frame) then Values[I] := FloatToStr(V[I]);
          end;
          if not InputQuery(Format('Frame %d - empty removes key here',[Doc.Frame+1]),
            Prompts,Values) then Exit;
          for I := 0 to 5 do
            if Trim(Values[I])='' then Keys.Remove(I,Doc.Frame)
            else Keys.Put(I,Doc.Frame,StrToFloat(Values[I]));
          Data := Keys.Encode;
          if Data=T.PropertyKeys then Exit;
          SaveStep;
          T.PropertyKeys := Data;
        finally
          Keys.Free;
        end;
      end
      else
      begin
        if not T.IsPath then raise EArgumentException.Create('Bind an FMX TPath to tween a polygon');
        Values := T.Morph.Split(['|']);
        if Length(Values)<>4 then
          Values := TArray<string>.Create('0',IntToStr(Max(1,Doc.Duration-1)),
            '0,0 100,0 100,100 0,100','50,0 100,50 50,100 0,50');
        Values[0] := IntToStr(StrToInt(Values[0])+1);
        Values[1] := IntToStr(StrToInt(Values[1])+1);
        if not InputQuery('Polygon tween - empty start points clears',
          ['First frame','Last frame','Start points (x,y pairs)','End points (x,y pairs)'],Values) then Exit;
        Data := '';
        if Trim(Values[2])<>'' then
        begin
          First := StrToInt(Values[0]);
          Last := StrToInt(Values[1]);
          if (First<1) or (Last<=First) or (Last>Doc.Duration) then
            raise ERangeError.Create('Choose two ordered frames within this timeline');
          Data := IntToStr(First-1)+'|'+IntToStr(Last-1)+'|'+Values[2]+'|'+Values[3];
          with TMotionTrack.Create(nil) do
          try
            Morph := Data;
          finally
            Free;
          end;
        end;
        if T.Morph=Data then Exit;
        SaveStep;
        T.Morph := Data;
      end;
    end;
    RefreshView;
  except
    on E: Exception do MessageDlg(E.Message,mtError,[mbOK],0);
  end;
end;

procedure TMotionWindow.ActionClick(Sender: TObject);
var
  ID: Integer;
  T: TMotionTrack;
  P: TMotionPose;
  Values: TArray<string>;
  NewName: string;
  Dest: Integer;
  Current: TBytes;
  Scratch: TMotionChannel;
  PX, PY: Double;
begin
  ID := TComponent(Sender).Tag;
  if ID in [5,11,12,13] then
  begin
    StopPlayback;
    EditKeys(ID);
    Exit;
  end;
  if ID in [15,16] then
  begin
    if ID = 15 then Cell := Max(12, Cell - 4) else Cell := Min(48, Cell + 4);
    RefreshView;
    Exit;
  end;
  if ID = 8 then
  begin
    if not Timer.Enabled then
    begin
      Doc.Frame := Playback.FrameAt(Doc.Frame,0,FPS);
      SingleCell;
      RefreshView;
    end;
    StartFrame := Doc.Frame;
    Clock := TStopwatch.StartNew;
    Timer.Enabled := not Timer.Enabled;
    if Assigned(Audio) then
    begin
      Audio.Sync(Doc.Frame,FPS,Timer.Enabled and (Playback.First < Playback.Last));
      if Audio.LastError <> '' then Status.Caption := Audio.LastError;
    end;
    Exit;
  end;
  StopPlayback;
  case ID of
    68: begin
      Lanes.Visible := not Lanes.Visible;
      if Lanes.Visible then
        TimelinePanel.Height := Min(344,Max(245,ClientHeight-245))
      else TimelinePanel.Height := 212;
      RefreshView;
      Exit;
    end;
    65..67: begin
      AnimationAction(ID);
      Exit;
    end;
    62: begin
      T := Selected;
      if (T = nil) or not Editable(Doc.Row,1) then Exit;
      if T.Channel.Count = 0 then
      begin
        Status.Caption := 'Insert a key before editing the property graph.';
        Exit;
      end;
      Scratch := TMotionChannel.Create;
      try
        Scratch.Assign(T.Channel);
        if not EditMotionGraph(Scratch,Doc.Duration,Doc.Frame) then Exit;
        SaveStep;
        T.Channel.Assign(Scratch);
      finally
        Scratch.Free;
      end;
      RefreshView;
      Exit;
    end;
    63,64: begin
      T := Selected;
      if (T = nil) or not Editable(Doc.Row,1) then Exit;
      if ID = 64 then
      begin
        if not T.OverridePivot then Exit;
        SaveStep;
        T.OverridePivot := False;
      end
      else
      begin
        Values := TArray<string>.Create(FloatToStr(100*T.EffectivePivotX),
          FloatToStr(100*T.EffectivePivotY));
        if not InputQuery('Rotation pivot for entire track',
          ['Horizontal (% from left)','Vertical (% from top)'],Values) then Exit;
        if not TryStrToFloat(Values[0],PX) or not TryStrToFloat(Values[1],PY)
          or not InRange(PX,0.0,100.0) or not InRange(PY,0.0,100.0) then
        begin
          Status.Caption := 'Pivot percentages must be between 0 and 100.';
          Exit;
        end;
        SaveStep;
        T.PivotX := PX/100;
        T.PivotY := PY/100;
        T.OverridePivot := True;
      end;
      RefreshView;
      Exit;
    end;
    49,50: begin
      T := Selected;
      if (T = nil) or T.Locked then Exit;
      SaveStep;
      if ID = 49 then T.Guide := not T.Guide else T.Mask := not T.Mask;
      RefreshView;
      Exit;
    end;
    58: begin
      LinkSymbol(nil);
      Exit;
    end;
    51..53,56,57,59..61: begin
      MediaAction(ID);
      Exit;
    end;
    47,48: begin
      if (Selected = nil) or (KeyArea.Top < 0) or (KeyArea.Bottom > Doc.Tracks.Count) then Exit;
      if (KeyArea.Height > 1) and (Folded.Count > 0) then Exit;
      for Dest := KeyArea.Top to KeyArea.Bottom-1 do
      begin
        T := Doc.Tracks[Dest];
        if T.Locked or (T.SourceTimeline = nil) then
        begin
          Status.Caption := 'Select only unlocked linked rows.';
          Exit;
        end;
      end;
      SaveStep;
      for Dest := KeyArea.Top to KeyArea.Bottom-1 do
      begin
        T := Doc.Tracks[Dest];
        if (ID = 47) and (T.EffectiveChannel <> T.Channel) then
        begin
          T.PropertyKeys := T.EffectivePropertyKeys;
          T.Channel.Assign(T.EffectiveChannel);
        end;
        T.SourceTimeline := nil;
        T.SourceTrackName := '';
      end;
      RefreshView;
      Exit;
    end;
    40,41: begin
      ClipAction(ID);
      Exit;
    end;
    42..46: begin
      FolderAction(ID);
      Exit;
    end;
    29..32: begin
      Limited := ID <> 31;
      case ID of
        29: begin
          Playback.First := Doc.Frame;
          Playback.Last := Max(Playback.First,Playback.Last);
        end;
        30: begin
          Playback.Last := Doc.Frame;
          Playback.First := Min(Playback.First,Playback.Last);
        end;
        32: begin
          Playback.First := KeyArea.Left;
          Playback.Last := KeyArea.Right - 1;
        end;
      end;
      RefreshView;
      Exit;
    end;
    27: begin
      InsertPreset;
      Exit;
    end;
    28: begin
      Dest := PathIndex;
      if (Dest < 0) or not Editable(Doc.Row,1) then Exit;
      if not Selected.Channel[Dest].Curved then Exit;
      SaveStep;
      Selected.Channel.SetBend(Selected.Channel[Dest].Frame,0,0);
      RefreshView;
      Exit;
    end;
    23: begin
      if Preview = nil then Preview := TMotionPreview.Create(Self);
      UpdatePreview;
      Exit;
    end;
    24: begin
      RecordPose;
      Exit;
    end;
    25: begin
      if Assigned(AutoKey) and AutoKey.Checked then Monitor(nil);
      Current := TrackData(Source);
      if (Length(Current) <> Length(Baseline)) or
        not CompareMem(@Current[0],@Baseline[0],Length(Current)) then
      begin
        Status.Caption := 'Source changed. Revert to load it before applying.';
        Exit;
      end;
      Source.Tracks := Doc.Tracks;
      Source.FrameCount := Doc.Duration;
      Source.FrameLabels := Doc.Labels;
      Source.SetWave(Doc.Wave);
      Baseline := TrackData(Source);
      Dirty := False;
      RefreshView;
      if Assigned(AfterApply) then AfterApply(Self);
      Exit;
    end;
    26: begin
      Reload;
      Exit;
    end;
  end;
  T := Selected;
  if (T = nil) and (ID in [2,3,4,5,9,10,17..22]) then Exit;
  if (ID in [2,3,4,9,10,17,20,21]) and not Editable(Doc.Row, 1) then Exit;
  case ID of
    1: begin
      if Targets.ItemIndex < 0 then Exit;
      SaveStep;
      T := Doc.Tracks.Bind(TMotionTarget(Targets.Items.Objects[Targets.ItemIndex]));
      Doc.Row := T.Index;
    end;
    2: begin
      if Doc.Duration >= MaxMotionFrames then Exit;
      SaveStep;
      T.Channel.InsertHold(Doc.Frame);
      Inc(Doc.Duration);
    end;
    3,4: begin
      SaveStep;
      P := T.Channel.Sample(Doc.Frame);
      if not P.Visible then P := T.Capture;
      P.Visible := ID = 3;
      T.Channel.Put(Doc.Frame, P, CurrentEase);
    end;
    17: begin
      NewName := T.TrackName;
      if not InputQuery('Rename track', 'Track name (empty uses component name)', NewName) then Exit;
      if Trim(NewName) = T.TrackName then Exit;
      SaveStep;
      T.TrackName := Trim(NewName);
    end;
    18: begin
      SaveStep;
      T.Locked := not T.Locked;
    end;
    19: begin
      SaveStep;
      T.Hidden := not T.Hidden;
    end;
    20,21: begin
      if ID = 20 then Dest := Doc.Row - 1 else Dest := Doc.Row + 1;
      if (Dest < 0) or (Dest >= Doc.Tracks.Count) then Exit;
      if not Editable(Dest, 1) then Exit;
      SaveStep;
      T.Index := Dest;
      Doc.Row := Dest;
    end;
    22: begin
      CustomEase;
      Exit;
    end;
    6: Restore(UndoList, RedoList);
    7: Restore(RedoList, UndoList);
    10: begin
      P := T.SamplePose(Doc.Frame);
      if not P.Visible then P := T.Capture;
      Values := TArray<string>.Create(FloatToStr(P.X), FloatToStr(P.Y),
        FloatToStr(P.Angle), FloatToStr(P.ScaleX), FloatToStr(P.ScaleY),
        FloatToStr(P.Opacity));
      if not InputQuery('Edit pose', ['X', 'Y', 'Rotation (degrees)', 'Scale X',
        'Scale Y', 'Opacity (0..1)'], Values) then Exit;
      P.X := StrToFloat(Values[0]);
      P.Y := StrToFloat(Values[1]);
      P.Angle := StrToFloat(Values[2]);
      P.ScaleX := StrToFloat(Values[3]);
      P.ScaleY := StrToFloat(Values[4]);
      P.Opacity := EnsureRange(StrToFloat(Values[5]), 0.0, 1.0);
      P.Visible := True;
      SaveStep;
      StorePose(P);
    end;
    9: begin
      SaveStep;
      T.Free;
      Doc.Row := Max(0, Doc.Row - 1);
    end;
  end;
  RefreshView;
end;

procedure TMotionWindow.ChangeEase(Sender: TObject);
var
  I: Integer;
  K: TMotionKey;
begin
  if (Selected = nil) or (Easing.ItemIndex < 0) then Exit;
  StopPlayback;
  if not Editable(Doc.Row, 1) then
  begin
    Easing.ItemIndex := Ord(CurrentEase);
    Exit;
  end;
  if Easing.ItemIndex = Ord(meCustom) then
  begin
    CustomEase;
    Exit;
  end;
  I := Selected.Channel.Find(Doc.Frame);
  if I < 0 then Exit;
  SaveStep;
  K := Selected.Channel[I];
  Selected.Channel.Put(K.Frame, K.Pose, TMotionEase(Easing.ItemIndex));
  RefreshView;
end;

procedure TMotionWindow.HandleKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  ID: Integer;
begin
  if Drag or Scrub or Assigned(Pending) then Exit;
  if SpanLength.Focused or Presets.DroppedDown then Exit;
  if Targets.DroppedDown or Easing.DroppedDown then Exit;
  if (Shift = []) and ((Key = VK_HOME) or (Key = VK_END) or
     (Key = VK_OEM_COMMA) or (Key = VK_OEM_PERIOD)) then
  begin
    StopPlayback;
    case Key of
      VK_HOME: Doc.Frame := 0;
      VK_END: Doc.Frame := Doc.Duration - 1;
      VK_OEM_COMMA: Doc.Frame := Max(0, Doc.Frame - 1);
      VK_OEM_PERIOD: Doc.Frame := Min(Doc.Duration - 1, Doc.Frame + 1);
    end;
    Key := 0;
    SingleCell;
    RefreshView;
    Exit;
  end;
  if Shift = [ssCtrl] then
    case Key of
      Ord('C'): ID := 11;
      Ord('X'): ID := 12;
      Ord('V'): ID := 13;
      Ord('Z'): ID := 6;
      Ord('Y'): ID := 7;
    else Exit end
  else if Shift = [] then
    case Key of
      VK_DELETE: ID := 5;
      VK_F5: ID := 2;
      VK_F6: ID := 3;
      VK_F7: ID := 4;
      VK_RETURN: ID := 8;
    else Exit end
  else Exit;
  Key := 0;
  Tag := ID;
  ActionClick(Self);
end;

procedure TMotionWindow.StopPlayback;
begin
  if Assigned(Timer) then Timer.Enabled := False;
  if Assigned(Audio) then Audio.Sync(Doc.Frame,FPS,False);
end;

procedure TMotionWindow.RestoreAudio;
begin
  FreeAndNil(Audio);
  if Length(Doc.Wave)>0 then Audio := TMotionAudio.FromBytes(Doc.Wave);
end;

procedure TMotionWindow.MediaAction(ID: Integer);
var
  OpenFile: TOpenDialog;
  SaveFile: TSaveDialog;
  NewAudio, Overlay: TMotionAudio;
  Wave: TBytes;
  Values: TArray<string>;
  Gain: string;
  First, Last: Integer;
  procedure ReplaceWave(const Data: TBytes);
  var
    Player: TMotionAudio;
  begin
    Player := TMotionAudio.FromBytes(Data);
    try
      SaveStep;
      Doc.Wave := Data;
      Audio.Free;
      Audio := Player;
      Player := nil;
    finally
      Player.Free;
    end;
    RefreshView;
  end;
begin
  try
    if (ID in [59,60]) and (Audio = nil) then
    begin
      Status.Caption := 'Embed a WAV before editing or mixing audio.';
      Exit;
    end;
    if ID = 59 then
    begin
      First := 0;
      Last := Doc.Duration-1;
      if KeyArea.Width > 1 then
      begin
        First := KeyArea.Left;
        Last := KeyArea.Right-1;
      end;
      Values := TArray<string>.Create(IntToStr(First+1),IntToStr(Last+1),'100','0','0');
      if not InputQuery('Keep audio range and move it to frame 1',
        ['First frame','Last frame (inclusive)','Volume (%)','Fade in (frames)',
        'Fade out (frames)'],Values) then Exit;
      First := StrToInt(Values[0]);
      Last := StrToInt(Values[1]);
      if (First < 1) or (Last < First) or (Last > MaxMotionFrames) then
        raise ERangeError.Create('Invalid audio frame range');
      Wave := Audio.EditWave(First-1,Last-1,FPS,StrToFloat(Values[2])/100,
        StrToInt(Values[3]),StrToInt(Values[4]));
      ReplaceWave(Wave);
      Exit;
    end;
    if ID in [53,56,57,61] then
    begin
      SaveFile := TSaveDialog.Create(nil);
      try
        case ID of
          53: begin
            SaveFile.Filter := 'Animated SVG|*.svg';
            SaveFile.DefaultExt := 'svg';
          end;
          56: begin
            SaveFile.Filter := 'Animated GIF|*.gif';
            SaveFile.DefaultExt := 'gif';
          end;
          61: begin
            SaveFile.Filter := 'Uncompressed AVI|*.avi';
            SaveFile.DefaultExt := 'avi';
          end;
          57: begin
            SaveFile.Filter := 'Offline HTML player|*.html';
            SaveFile.DefaultExt := 'html';
          end;
        end;
        SaveFile.Options := [ofOverwritePrompt,ofPathMustExist,ofNoChangeDir];
        if not SaveFile.Execute then Exit;
        case ID of
          53: ExportMotionSVG(SaveFile.FileName,Doc.Tracks,Doc.Duration,FPS,Source);
          56: ExportMotionGIF(SaveFile.FileName,Doc.Tracks,Doc.Duration,FPS,Source);
          61: ExportMotionAVI(SaveFile.FileName,Doc.Tracks,Doc.Duration,FPS,Source,Doc.Wave);
          57: ExportMotionHTML(SaveFile.FileName,Doc.Tracks,Doc.Duration,FPS,Source,Doc.Wave);
        end;
        Status.Caption := 'Published ' + ExtractFileName(SaveFile.FileName);
      finally
        SaveFile.Free;
      end;
      Exit;
    end;
    if ID = 52 then
    begin
      if not Assigned(Audio) then Exit;
      SaveStep;
      Doc.Wave := nil;
      FreeAndNil(Audio);
    end
    else
    begin
      OpenFile := TOpenDialog.Create(nil);
      try
        OpenFile.Filter := 'PCM WAV|*.wav';
        OpenFile.Options := [ofFileMustExist,ofNoChangeDir];
        if not OpenFile.Execute then Exit;
        if ID = 60 then
        begin
          Gain := '100';
          if not InputQuery('Mix at frame '+IntToStr(Doc.Frame+1),'Overlay volume (%)',Gain) then Exit;
          Overlay := TMotionAudio.Create(OpenFile.FileName);
          try
            Wave := Audio.MixWave(Overlay,Doc.Frame,FPS,StrToFloat(Gain)/100);
          finally
            Overlay.Free;
          end;
          ReplaceWave(Wave);
          Exit;
        end;
        NewAudio := TMotionAudio.Create(OpenFile.FileName);
        try
          SaveStep;
          Doc.Wave := NewAudio.WaveBytes;
          Audio.Free;
          Audio := NewAudio;
          NewAudio := nil;
        finally
          NewAudio.Free;
        end;
      finally
        OpenFile.Free;
      end;
    end;
    RefreshView;
  except
    on E: Exception do MessageDlg(E.Message,mtError,[mbOK],0);
  end;
end;

procedure TMotionWindow.Tick(Sender: TObject);
var
  NextFrame: Integer;
begin
  if not Showing then
  begin
    StopPlayback;
    Exit;
  end;
  NextFrame := Playback.FrameAt(StartFrame,Clock.ElapsedMilliseconds,FPS);
  if NextFrame = Doc.Frame then Exit;
  Doc.Frame := NextFrame;
  if Assigned(Audio) then Audio.Sync(Doc.Frame,FPS,True);
  SingleCell;
  RefreshView;
end;

procedure TMotionWindow.PaintGrid(Sender: TObject);
var
  C: TCanvas;
  I, F, X, Y, K, First, Last, R, Slot: Integer;
  A: TMotionChannel;
  Title: string;

  procedure DrawRuler;
  const
    FlagColor = $8AE2A5;
  var
    Names: TArray<string>;
    J, N, Sep, LeftX, RightX, Limit, TickWidth: Integer;
    Entry, Marker, Tick: string;
  begin
    if Last < First then Exit;
    // FrameLabels can be edited directly in the inspector. Index only visible
    // cells per repaint so labels cannot go stale after an in-place change.
    SetLength(Names, Last - First + 1);
    if Assigned(Source) then
      for J := 0 to Doc.Labels.Count - 1 do
      begin
        Entry := Doc.Labels[J];
        Sep := Pos('=', Entry);
        if Sep < 2 then Continue;
        if not TryStrToInt(Trim(Copy(Entry, Sep + 1, MaxInt)), N) then Continue;
        if (N < First) or (N > Last) then Continue;
        Marker := Trim(Copy(Entry, 1, Sep - 1));
        if Marker = '' then Continue;
        if Names[N-First] = '' then Names[N-First] := Marker
        else Names[N-First] := Names[N-First] + ', ' + Marker;
      end;
    C.Brush.Style := bsClear;
    C.Font.Color := clWhite;
    if Assigned(Audio) then
      C.TextRect(Rect(0,0,LabelWidth-1,RowHeight),8,5,ExtractFileName(Audio.FileName))
    else C.TextOut(8, 5, 'TRACKS');
    // Reserve number widths first. A marker may use only the gap between
    // adjacent ticks and flags. Its flag remains visible even in a tight gap.
    TickWidth := C.TextWidth(IntToStr(Last + 1)) + 6;
    Limit := Grid.Width;
    for N := Last downto First do
    begin
      LeftX := LabelWidth + (N - First) * Cell;
      RightX := LeftX + 3;
      if (N = 0) or ((N + 1) mod 5 = 0) then
      begin
        Tick := IntToStr(N + 1);
        C.Font.Color := clWhite;
        C.TextOut(RightX, 4, Tick);
        Inc(RightX, C.TextWidth(Tick) + 5);
        Limit := Min(Limit, LeftX + 5 * Cell);
      end;
      Marker := Names[N-First];
      if Marker <> '' then
      begin
        C.Pen.Color := FlagColor;
        C.Brush.Color := FlagColor;
        C.Brush.Style := bsSolid;
        C.Polygon([Point(LeftX+3,RowHeight-7),Point(LeftX+10,RowHeight-7),
          Point(LeftX+3,RowHeight-2)]);
        C.Brush.Style := bsClear;
        C.Font.Color := FlagColor;
        if (N >= 4) and ((N+1) mod 5 <> 0) then
          RightX := Max(RightX, LeftX - ((N+1) mod 5) * Cell + TickWidth);
        if RightX + C.TextWidth(Marker) + 3 <= Limit then C.TextOut(RightX,4,Marker);
      end;
      if (N = 0) or ((N+1) mod 5 = 0) or (Marker <> '') then Limit := LeftX;
    end;
    C.Brush.Style := bsSolid;
    C.Font.Color := clWhite;
  end;

  procedure DrawSpans(Channel: TMotionChannel; TopY: Integer);
  var
    J, L, H, MidY, PX, PY, Step: Integer;
    StartKey, EndKey: TMotionKey;
  begin
    J := Max(0, Channel.Find(First));
    MidY := TopY + RowHeight div 2;
    while J + 1 < Channel.Count do
    begin
      StartKey := Channel[J];
      if StartKey.Frame > Last then Break;
      Inc(J);
      EndKey := Channel[J];
      if not StartKey.Pose.Visible or not EndKey.Pose.Visible or
        (StartKey.Ease = meHold) then Continue;
      L := Max(LabelWidth + 2, LabelWidth + (StartKey.Frame - First) * Cell + Cell div 2 + 6);
      H := Min(Grid.Width - 3, LabelWidth + (EndKey.Frame - First) * Cell + Cell div 2 - 6);
      if H - L < 7 then Continue;
      C.Pen.Color := $48311E;
      C.MoveTo(L, MidY);
      if StartKey.Curved then
      begin
        C.Pen.Color := $56345C;
        for Step := 1 to 12 do
        begin
          PX := L + Round((H-L) * Step / 12);
          PY := MidY - Round(Sin(Pi * Step / 12) * 6);
          C.LineTo(PX, PY);
        end;
      end
      else C.LineTo(H, MidY);
      C.MoveTo(H-4, MidY-3);
      C.LineTo(H, MidY);
      C.LineTo(H-4, MidY+3);
    end;
  end;

begin
  C := Grid.Canvas;
  C.Brush.Color := $302922;
  C.FillRect(Grid.ClientRect);
  C.Font.Color := clWhite;
  First := Scroll.Position;
  Last := Min(Doc.Duration - 1, First + (Grid.Width - LabelWidth) div Cell);
  if Assigned(Audio) then
  begin
    C.Brush.Color := $77653B;
    for F := First to Last do
    begin
      X := LabelWidth + (F-First)*Cell;
      Y := Round(Audio.Peak(F,FPS)*(RowHeight div 2-1));
      C.FillRect(Rect(X+1,RowHeight div 2-Y,X+Cell-1,RowHeight div 2+Y+1));
    end;
  end;
  DrawRuler;
  for Slot := Rows.Position to Min(High(RowMap), Rows.Position + Grid.Height div RowHeight) do
  begin
    I := RowMap[Slot];
    Y := (Slot - Rows.Position + 1) * RowHeight;
    C.Brush.Color := $403831;
    if I = Doc.Row then C.Brush.Color := $946031;
    Title := Doc.Tracks[I].DisplayName;
    if Assigned(Doc.Tracks[I].SourceTimeline) then
      if Doc.Tracks[I].EffectiveChannel = Doc.Tracks[I].Channel then
        Title := '[missing] ' + Title
      else Title := '[link] ' + Title;
    if Doc.Tracks[I].Folder <> '' then
    begin
      Title := Doc.Tracks[I].Folder + ' / ' + Title;
      if FoldRoot(Doc.Tracks[I].Folder,Folded) <> '' then Title := '[+] ' + Title;
    end;
    if Doc.Tracks[I].PropertyKeys<>'' then Title := '[keys] '+Title;
    if Doc.Tracks[I].Morph<>'' then Title := '[shape] '+Title;
    if Doc.Tracks[I].Guide then Title := '[guide] ' + Title;
    if Doc.Tracks[I].Mask then Title := '[mask] ' + Title;
    if Doc.Tracks[I].Hidden then Title := '[off] ' + Title;
    if Doc.Tracks[I].Locked then Title := '[lock] ' + Title;
    C.TextRect(Rect(0,Y,LabelWidth-1,Y+RowHeight-1), 8, Y+5, Title);
    A := Doc.Tracks[I].EffectiveChannel;
    K := A.Find(First);
    for F := First to Last do
    begin
      X := LabelWidth + (F - First) * Cell;
      if (K + 1 < A.Count) and (A[K + 1].Frame = F) then Inc(K);
      C.Brush.Color := $453D38;
      if (K >= 0) and A[K].Pose.Visible then
      begin
        C.Brush.Color := $A59B91;
        if (K + 1 < A.Count) and A[K+1].Pose.Visible and (A[K].Ease <> meHold) then
          C.Brush.Color := $DBA789;
      end;
      if KeyArea.Contains(Point(F,I)) then C.Brush.Color := $AD8045;
      if Assigned(Pending) and (I >= KeyArea.Top) and (I < KeyArea.Bottom)
        and (F >= DropFrame) and (F < DropFrame + KeyArea.Width) then
      begin
        if ValidDrop then C.Brush.Color := $83C765 else C.Brush.Color := $6757D8;
      end;
      if (F = Doc.Frame) and (I = Doc.Row) then C.Brush.Color := $64C9FF;
      C.FillRect(Rect(X,Y,X+Cell-1,Y+RowHeight-1));
      if (K >= 0) and (A[K].Frame = F) then
      begin
        C.Pen.Color := $36261F;
        if A[K].Pose.Visible then C.Brush.Color := $36261F else C.Brush.Color := clWhite;
        C.Ellipse(X+Cell div 2-4,Y+9,X+Cell div 2+5,Y+18);
      end;
    end;
    DrawSpans(A,Y);
  end;
  if Limited then
  begin
    C.Brush.Color := $72DFAC;
    X := LabelWidth + (Playback.First - First) * Cell;
    R := LabelWidth + (Playback.Last - First + 1) * Cell;
    if (X < Grid.Width) and (R > LabelWidth) then
      C.FillRect(Rect(Max(LabelWidth,X),RowHeight-3,Min(R,Grid.Width),RowHeight));
    if X >= LabelWidth then C.FillRect(Rect(X,RowHeight-10,X+6,RowHeight));
    if R > LabelWidth then C.FillRect(Rect(R-6,RowHeight-10,R,RowHeight));
  end;
  if (Doc.Frame < First) or (Doc.Frame > Last) then Exit;
  R := LabelWidth + (Doc.Frame - First) * Cell;
  C.Brush.Color := $5646F4;
  C.FillRect(Rect(R,0,R+Cell,4));
  C.FillRect(Rect(R,4,R+2,Grid.Height));
end;

function TMotionWindow.StageHandle(X, Y: Integer): Integer;
var
  I, Distance, Best: Integer;
begin
  Result := -1;
  if not HandlesVisible or PathMode.Checked then Exit;
  Best := GripSize + 3;
  for I := High(HandlePoints) downto 0 do
  begin
    Distance := Max(Abs(HandlePoints[I].X-X), Abs(HandlePoints[I].Y-Y));
    if Distance < Best then
    begin
      Best := Distance;
      Result := I;
    end;
  end;
end;

procedure TMotionWindow.TransformPose(var Pose: TMotionPose; X,Y: Integer;
  Proportional: Boolean);
var
  Target: TPreviewAccess;
  DX, DY, W, H, DW, DH, S, C, AX, AY, RX, RY, Factor, Angle, Delta: Double;
begin
  if ActiveHandle = 4 then
  begin
    if (X <> DragPivot.X) or (Y <> DragPivot.Y) then
    begin
      Angle := ArcTan2(Y-DragPivot.Y,X-DragPivot.X);
      Delta := Angle - PreviousAngle;
      if Delta > Pi then Delta := Delta - 2*Pi;
      if Delta < -Pi then Delta := Delta + 2*Pi;
      DragAngle := DragAngle + RadToDeg(Delta);
      PreviousAngle := Angle;
    end;
    if Proportional then Pose.Angle := Round(DragAngle/15)*15
    else Pose.Angle := DragAngle;
    Exit;
  end;
  DX := (X-Origin.X)/Zoom;
  DY := (Y-Origin.Y)/Zoom;
  if ActiveHandle < 0 then
  begin
    Pose.X := Pose.X + DX;
    Pose.Y := Pose.Y + DY;
    Exit;
  end;
  Target := TPreviewAccess(Selected.Target);
  if (Target.Width <= 0) or (Target.Height <= 0) then Exit;
  W := Target.Width*StartPose.ScaleX;
  H := Target.Height*StartPose.ScaleY;
  // Measure the pointer displacement in the rotated object's local axes.
  S := Sin(DegToRad(StartPose.Angle));
  C := Cos(DegToRad(StartPose.Angle));
  AX := Ord(ActiveHandle in [0,3]);
  AY := Ord(ActiveHandle in [0,1]);
  DW := (C*DX + S*DY)*(1-2*AX);
  DH := (C*DY - S*DX)*(1-2*AY);
  if Proportional and (W*W+H*H > 0) then
  begin
    Factor := (W*DW + H*DH)/(W*W+H*H);
    DW := W*Factor;
    DH := H*Factor;
  end;
  Pose.ScaleX := (W+DW)/Target.Width;
  Pose.ScaleY := (H+DH)/Target.Height;
  // Compensate for the moving rotation center to pin the opposite corner.
  RX := Selected.EffectivePivotX;
  RY := Selected.EffectivePivotY;
  Pose.X := Pose.X - RX*DW - C*(AX-RX)*DW + S*(AY-RY)*DH;
  Pose.Y := Pose.Y - RY*DH - S*(AX-RX)*DW - C*(AY-RY)*DH;
end;

procedure TMotionWindow.PaintStage(Sender: TObject);
const
  Paper = $332B25;
var
  C: TCanvas;
  I, BaseX, BaseY: Integer;

  procedure FitDocument;
  var
    Row, J: Integer;
    T: TMotionTrack;
    A: TMotionChannel;
    K: TMotionKey;
    P: TMotionPose;
    RightEdge, BottomEdge, W, H, CX, CY, Radius: Double;
    Rotates: Boolean;
    MarginX, MarginY: Double;
  begin
    MarginX := 0;
    MarginY := 0;
    FitLeft := 0;
    FitTop := 0;
    RightEdge := 640;
    BottomEdge := 360;
    for Row := 0 to Doc.Tracks.Count - 1 do
    begin
      T := Doc.Tracks[Row];
      if T.Hidden or (T.Target = nil) then Continue;
      A := T.EffectiveChannel;
      for J := 0 to A.Count - 1 do
      begin
        K := A[J];
        P := K.Pose;
        if not P.Visible then Continue;
        if K.Curved then
        begin
          MarginX := Max(MarginX,Abs(K.BendX));
          MarginY := Max(MarginY,Abs(K.BendY));
        end;
        W := T.Target.Width * P.ScaleX;
        H := T.Target.Height * P.ScaleY;
        // Bound both ends of a rotation tween with circles. This also
        // encloses intermediate angles without visiting every frame.
        Rotates := (P.Angle <> 0) or
          ((J > 0) and (A[J-1].Ease <> meHold) and (A[J-1].Pose.Angle <> 0)) or
          ((J+1 < A.Count) and (K.Ease <> meHold) and (A[J+1].Pose.Angle <> 0));
        if Rotates then
        begin
          CX := W * T.EffectivePivotX;
          CY := H * T.EffectivePivotY;
          Radius := Hypot(Max(Abs(CX), Abs(W-CX)), Max(Abs(CY), Abs(H-CY)));
          FitLeft := Min(FitLeft, P.X + CX - Radius);
          FitTop := Min(FitTop, P.Y + CY - Radius);
          RightEdge := Max(RightEdge, P.X + CX + Radius);
          BottomEdge := Max(BottomEdge, P.Y + CY + Radius);
        end
        else
        begin
          FitLeft := Min(FitLeft, P.X + Min(0.0,W));
          FitTop := Min(FitTop, P.Y + Min(0.0,H));
          RightEdge := Max(RightEdge, P.X + Max(0.0,W));
          BottomEdge := Max(BottomEdge, P.Y + Max(0.0,H));
        end;
      end;
    end;
    FitLeft := FitLeft - MarginX;
    FitTop := FitTop - MarginY;
    FitWidth := RightEdge + MarginX - FitLeft;
    FitHeight := BottomEdge + MarginY - FitTop;
  end;

  procedure DrawGuide;
  var
    J, N, X, Y: Integer;
    A, B: TMotionKey;
    U, Offset: Double;
    Marker: TPoint;
  begin
    J := PathIndex;
    if J < 0 then Exit;
    A := Selected.EffectiveChannel[J];
    B := Selected.EffectiveChannel[J+1];
    C.Pen.Color := $B9DE60;
    Marker := Point(0,0);
    for N := 0 to 48 do
    begin
      U := N / 48;
      Offset := 4 * U * (1 - U);
      X := BaseX + Round((A.Pose.X + U * (B.Pose.X - A.Pose.X) +
        Offset * A.BendX - FitLeft) * Zoom);
      Y := BaseY + Round((A.Pose.Y + U * (B.Pose.Y - A.Pose.Y) +
        Offset * A.BendY - FitTop) * Zoom);
      if N = 0 then C.MoveTo(X,Y) else C.LineTo(X,Y);
      if N = 24 then Marker := Point(X,Y);
    end;
    C.Brush.Color := C.Pen.Color;
    C.Ellipse(Marker.X-5,Marker.Y-5,Marker.X+6,Marker.Y+6);
  end;

  procedure Outline(Index, Frame: Integer; Color: TColor);
  var
    P: TMotionPose;
    Target: TMotionTarget;
    Corners: array[0..3] of TPoint;
    Mid: TPoint;
    J, Stem: Integer;
    W, H, CX, CY, Sine, Cosine, Strength, Angle: Double;
    Ink: TColor;
    Caption: string;
    function Vertex(X, Y: Double): TPoint;
    begin
      Result.X := BaseX + Round((P.X - FitLeft + CX +
        (X-CX)*Cosine - (Y-CY)*Sine) * Zoom);
      Result.Y := BaseY + Round((P.Y - FitTop + CY +
        (X-CX)*Sine + (Y-CY)*Cosine) * Zoom);
    end;
    function Tint(Channel, Background: Byte): Byte;
    begin
      Result := Round(Background + (Channel - Integer(Background)) * Strength);
    end;
  begin
    if (Frame < 0) or (Frame >= Doc.Duration) then Exit;
    if Doc.Tracks[Index].Hidden or (Solo.Checked and (Index <> Doc.Row)) then Exit;
    Target := Doc.Tracks[Index].Target;
    if Target = nil then Exit;
    P := Doc.Tracks[Index].SamplePose(Frame);
    if not P.Visible then Exit;
    W := Target.Width * P.ScaleX;
    H := Target.Height * P.ScaleY;
    CX := W * Doc.Tracks[Index].EffectivePivotX;
    CY := H * Doc.Tracks[Index].EffectivePivotY;
    Angle := DegToRad(P.Angle);
    Sine := Sin(Angle);
    Cosine := Cos(Angle);
    Corners[0] := Vertex(0,0);
    Corners[1] := Vertex(W,0);
    Corners[2] := Vertex(W,H);
    Corners[3] := Vertex(0,H);
    // Keep transparent keys discoverable in the editor.
    Strength := 0.20 + 0.80 * EnsureRange(P.Opacity, 0.0, 1.0);
    Ink := RGB(Tint(GetRValue(Color), GetRValue(Paper)),
      Tint(GetGValue(Color), GetGValue(Paper)), Tint(GetBValue(Color), GetBValue(Paper)));
    C.Pen.Color := Ink;
    C.Brush.Style := bsClear;
    C.Polygon(Corners);
    if Frame = Doc.Frame then
    begin
      Caption := Target.Name;
      if P.Opacity < 1 then Caption := Caption + Format(' %d%%', [Round(P.Opacity*100)]);
      C.Font.Color := Ink;
      C.TextOut(Corners[0].X+3,Corners[0].Y+3,Caption);
      if (Index = Doc.Row) and not PathMode.Checked and not Doc.Tracks[Index].Locked
        and (Doc.Tracks[Index].SourceTimeline = nil) then
      begin
        HandlesVisible := True;
        GripSize := Max(4,MulDiv(4,CurrentPPI,96));
        Pivot := Vertex(CX,CY);
        Mid := Vertex(W/2,0);
        Stem := GripSize*5;
        if H < 0 then Stem := -Stem;
        HandlePoints[4] := Point(Mid.X+Round(Stem*Sine), Mid.Y-Round(Stem*Cosine));
        // Move the rotation control to the opposite edge near the stage border.
        if (HandlePoints[4].X < GripSize) or (HandlePoints[4].Y < GripSize) or
          (HandlePoints[4].X >= Stage.Width-GripSize) or
          (HandlePoints[4].Y >= Stage.Height-GripSize) then
        begin
          Mid := Vertex(W/2,H);
          HandlePoints[4] := Point(Mid.X-Round(Stem*Sine),Mid.Y+Round(Stem*Cosine));
        end;
        C.Pen.Color := $64C9FF;
        C.MoveTo(Mid.X,Mid.Y);
        C.LineTo(HandlePoints[4].X,HandlePoints[4].Y);
        C.Brush.Style := bsSolid;
        C.Brush.Color := Paper;
        for J := 0 to 3 do
        begin
          HandlePoints[J] := Corners[J];
          C.Rectangle(Corners[J].X-GripSize,Corners[J].Y-GripSize,
            Corners[J].X+GripSize+1,Corners[J].Y+GripSize+1);
        end;
        C.Brush.Color := $64C9FF;
        C.Ellipse(HandlePoints[4].X-GripSize,HandlePoints[4].Y-GripSize,
          HandlePoints[4].X+GripSize+1,HandlePoints[4].Y+GripSize+1);
        C.Brush.Color := Paper;
        C.Ellipse(Pivot.X-3,Pivot.Y-3,Pivot.X+4,Pivot.Y+4);
      end;
    end;
    C.Brush.Style := bsSolid;
  end;
begin
  HandlesVisible := False;
  C := Stage.Canvas;
  C.Brush.Color := $211C19;
  C.FillRect(Stage.ClientRect);
  if (Stage.Width <= 32) or (Stage.Height <= 32) then Exit;
  if (FitWidth <= 0) and not Drag then FitDocument;
  if FitWidth <= 0 then Exit;
  Zoom := Min((Stage.Width - 32) / FitWidth, (Stage.Height - 32) / FitHeight);
  BaseX := (Stage.Width - Round(FitWidth * Zoom)) div 2;
  BaseY := (Stage.Height - Round(FitHeight * Zoom)) div 2;
  C.Brush.Color := Paper;
  C.FillRect(Rect(BaseX,BaseY,Stage.Width-BaseX,Stage.Height-BaseY));
  if Doc.Tracks.Count = 0 then
  begin
    C.Font.Color := clWhite;
    C.TextOut(BaseX+16,BaseY+16,'Choose a control above and click + Track.');
  end;
  if Onion.Checked then
    for I := 0 to Doc.Tracks.Count - 1 do
    begin
      Outline(I,Doc.Frame-2,$56497D);
      Outline(I,Doc.Frame+2,$836642);
      Outline(I,Doc.Frame-1,$8079DF);
      Outline(I,Doc.Frame+1,$E6AF67);
    end;
  for I := 0 to Doc.Tracks.Count - 1 do
    if I <> Doc.Row then Outline(I,Doc.Frame,$DBD5CA);
  if Selected <> nil then Outline(Doc.Row,Doc.Frame,$64C9FF);
  if PathMode.Checked then DrawGuide;
end;

procedure TMotionWindow.Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
var
  R,F: Integer;
begin
  if (Button <> mbLeft) and not ((Sender = Grid) and (Button = mbRight)) then Exit;
  RangeDrag := 0;
  FreeAndNil(Pending);
  StopPlayback;
  Drag := False;
  Scrub := False;
  if Sender = Grid then
  begin
    R := TrackAt(Y);
    F := EnsureRange(Scroll.Position + (X - LabelWidth) div Cell, 0, Doc.Duration - 1);
    if Button = mbRight then
    begin
      if (Y >= RowHeight) and (R < Doc.Tracks.Count) and (X >= LabelWidth)
        and not KeyArea.Contains(Point(F,R)) then
      begin
        Doc.Row := R;
        Doc.Frame := F;
        SingleCell;
      end
      else if (Y < RowHeight) and (X >= LabelWidth) then
      begin
        Doc.Frame := F;
        SingleCell;
      end
      else if (X < LabelWidth) and (R >= 0) and (R < Doc.Tracks.Count) then
      begin
        Doc.Row := R;
        SingleCell;
      end;
      RefreshView;
      Exit;
    end;
    if Limited and (Y < RowHeight) and (Y >= RowHeight-10) and (X >= LabelWidth) then
    begin
      if (F = Playback.First) and ((X-LabelWidth) mod Cell < 6) then RangeDrag := 1
      else if (F = Playback.Last) and ((X-LabelWidth) mod Cell >= Cell-6) then RangeDrag := 2;
      if RangeDrag <> 0 then
      begin
        Scrub := True;
        Exit;
      end;
    end;
    if (Y >= RowHeight) and (R < Doc.Tracks.Count) and (X >= LabelWidth) then
    begin
      if (ssShift in Shift) and (R <> Doc.Row) and (Folded.Count > 0) then
      begin
        Status.Caption := 'Expand all folders before selecting multiple rows.';
        Exit;
      end;
      if ssShift in Shift then
      begin
        Selecting := True;
        Scrub := True;
        MovePointer(Sender, Shift + [ssLeft], X, Y);
        Exit;
      end;
      if not KeyArea.Contains(Point(F,R)) then KeyArea := Rect(F,R,F+1,R+1);
      Doc.Row := R;
      Doc.Frame := F;
      if (Selected.SourceTimeline = nil) and Selected.Channel.HasKey(F) then
      begin
        if not Editable(KeyArea.Top, KeyArea.Height) then
        begin
          RefreshPaint(nil);
          Exit;
        end;
        Pending := TMotionBlock.Create(Channels(KeyArea.Top, KeyArea.Height),
          KeyArea.Left, KeyArea.Right - 1);
        GrabFrame := F;
        DropFrame := KeyArea.Left;
        ValidDrop := True;
        CopyDrag := ssCtrl in Shift;
        RefreshView;
        Exit;
      end;
    end;
    if (Y >= RowHeight) and (R < Doc.Tracks.Count) then Doc.Row := R;
    Scrub := X >= LabelWidth;
    Selecting := False;
    if Scrub then MovePointer(Sender,Shift + [ssLeft],X,Y)
    else
    begin
      SingleCell;
      RefreshView;
    end;
  end
  else if (Selected <> nil) and (Selected.Target <> nil) and (Zoom > 0) then
  begin
    if Selected.Hidden or not Editable(Doc.Row, 1) then Exit;
    if PathMode.Checked then
    begin
      R := PathIndex;
      if R < 0 then
      begin
        Status.Caption := 'Select a span between two visible keys.';
        Exit;
      end;
      PathKey := Selected.Channel[R];
    end;
    StartPose := Selected.SamplePose(Doc.Frame);
    if not StartPose.Visible then Exit;
    Stage.Repaint;
    ActiveHandle := StageHandle(X,Y);
    if (ssCtrl in Shift) and HandlesVisible and not PathMode.Checked then
    begin
      if (Abs(Selected.Target.Width*StartPose.ScaleX) < 0.001) or
         (Abs(Selected.Target.Height*StartPose.ScaleY) < 0.001) then Exit;
      ActiveHandle := 5;
      StartPivotX := Selected.EffectivePivotX;
      StartPivotY := Selected.EffectivePivotY;
    end;
    if ActiveHandle = 4 then
    begin
      DragPivot := Pivot;
      DragAngle := StartPose.Angle;
      PreviousAngle := ArcTan2(Y-DragPivot.Y,X-DragPivot.X);
    end;
    Origin := Point(X,Y);
    SavedDrag := False;
    Drag := True;
  end;
end;

procedure TMotionWindow.MovePointer(Sender: TObject; Shift: TShiftState; X,Y: Integer);
var
  P: TMotionPose;
  F, R, Source: Integer;
begin
  if not (ssLeft in Shift) then
  begin
    if Sender = Stage then
      case StageHandle(X,Y) of
        0,2: Stage.Cursor := crSizeNWSE;
        1,3: Stage.Cursor := crSizeNESW;
        4: Stage.Cursor := crCross;
      else
        Stage.Cursor := crDefault;
      end;
    Drag := False;
    Scrub := False;
    if Assigned(Pending) then
    begin
      FreeAndNil(Pending);
      Grid.Invalidate;
    end;
    Exit;
  end;
  if (Sender = Grid) and (Scrub or Assigned(Pending)) then
  begin
    F := EnsureRange(Scroll.Position + (X - LabelWidth) div Cell, 0, Doc.Duration - 1);
    if Assigned(Pending) then
    begin
      DropFrame := KeyArea.Left + F - GrabFrame;
      Source := KeyArea.Left;
      if CopyDrag then Source := -1;
      ValidDrop := Pending.CanPlace(Channels(KeyArea.Top, KeyArea.Height),
        DropFrame, Doc.Duration, Source);
      Grid.Invalidate;
      Exit;
    end;
    if RangeDrag <> 0 then
    begin
      if RangeDrag = 1 then Playback.First := Min(F,Playback.Last)
      else Playback.Last := Max(F,Playback.First);
      Doc.Frame := EnsureRange(F,Playback.First,Playback.Last);
      SingleCell;
    end
    else if Selecting then
    begin
      R := EnsureRange(TrackAt(Y), 0, Doc.Tracks.Count - 1);
      if Folded.Count > 0 then R := Doc.Row;
      KeyArea := Rect(Min(F,Doc.Frame),Min(R,Doc.Row),Max(F,Doc.Frame)+1,Max(R,Doc.Row)+1);
    end
    else
    begin
      Doc.Frame := F;
      SingleCell;
    end;
  end
  else if Drag and (Sender = Stage) then
  begin
    if (Selected = nil) or (Selected.Target = nil) or Selected.Hidden
      or Selected.Locked or Assigned(Selected.SourceTimeline) or (Zoom <= 0) then Exit;
    if not SavedDrag and (X = Origin.X) and (Y = Origin.Y) then Exit;
    if not SavedDrag then
    begin
      SaveStep;
      SavedDrag := True;
    end;
    if ActiveHandle = 5 then
    begin
      // The pivot itself is invariant under rotation. Use the original
      // bounds throughout the drag and keep authored positions untouched.
      if (Selected.Target.Width <= 0) or (Selected.Target.Height <= 0) then Exit;
      Selected.PivotX := EnsureRange(StartPivotX+(X-Origin.X)/
        (Zoom*Selected.Target.Width*StartPose.ScaleX),0.0,1.0);
      Selected.PivotY := EnsureRange(StartPivotY+(Y-Origin.Y)/
        (Zoom*Selected.Target.Height*StartPose.ScaleY),0.0,1.0);
      Selected.OverridePivot := True;
    end
    else if PathMode.Checked then
    begin
      if PathKey.Ease = meHold then
        Selected.Channel.Put(PathKey.Frame,PathKey.Pose,meLinear);
      Selected.Channel.SetBend(PathKey.Frame,PathKey.BendX+(X-Origin.X)/Zoom,
        PathKey.BendY+(Y-Origin.Y)/Zoom);
    end
    else
    begin
      P := StartPose;
      TransformPose(P,X,Y,ssShift in Shift);
      StorePose(P);
    end;
  end
  else Exit;
  RefreshView;
end;

procedure TMotionWindow.Up(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
begin
  if Button <> mbLeft then Exit;
  RangeDrag := 0;
  if Drag and SavedDrag then
  begin
    FitWidth := 0;
    Stage.Invalidate;
  end;
  Drag := False;
  Scrub := False;
  if Assigned(Pending) then
  begin
    try
      MovePointer(Sender, Shift + [ssLeft], X, Y);
      DropKeys;
    finally
      FreeAndNil(Pending);
      RefreshView;
    end;
    if not ValidDrop then Status.Caption := 'Drop blocked: occupied keys or insufficient space.';
  end;
end;

procedure SelectMotionTarget(Panel: TForm; Target: TMotionTarget);
var
  W: TMotionWindow;
  I: Integer;
begin
  if not (Panel is TMotionWindow) or (Target = nil) then Exit;
  W := TMotionWindow(Panel);
  if W.Drag or W.Scrub or Assigned(W.Pending) or not W.Showing then Exit;
  W.SyncTargets(nil);
  W.Targets.ItemIndex := W.Targets.Items.IndexOfObject(Target);
  for I := 0 to W.Doc.Tracks.Count - 1 do
    if W.Doc.Tracks[I].Target = Target then
    begin
      if I <> W.Doc.Row then
      begin
        W.Doc.Row := I;
        W.SingleCell;
        W.RefreshView;
      end;
      W.Monitor(nil);
      Exit;
    end;
end;

function MotionPanelDirty(Panel: TForm): Boolean;
begin
  Result := (Panel is TMotionWindow) and TMotionWindow(Panel).Dirty;
end;

function CreateMotionPanel(Host: TWinControl; Line: TMotionTimeline;
  OnApply: TNotifyEvent): TForm;
var
  W: TMotionWindow;
begin
  W := TMotionWindow.CreateNew(Host);
  try
    W.Embedded := True;
    W.AfterApply := OnApply;
    W.BorderStyle := bsNone;
    W.Setup(Line);
    W.Position := poDesigned;
    W.Parent := Host;
    W.SetBounds(0,0,Max(985,Host.ClientWidth),Max(490,Host.ClientHeight));
    W.Anchors := [akLeft,akTop,akRight,akBottom];
    W.Show;
    Result := W;
  except
    W.Free;
    raise;
  end;
end;

function EditMotionTimeline(Line: TMotionTimeline): Boolean;
var
  W: TMotionWindow;
begin
  W := TMotionWindow.CreateNew(nil);
  try
    W.Setup(Line);
    Result := W.ShowModal = mrOk;
    if Result then
    begin
      Line.Tracks := W.Doc.Tracks;
      Line.FrameCount := W.Doc.Duration;
      Line.FrameLabels := W.Doc.Labels;
      Line.SetWave(W.Doc.Wave);
    end;
  finally
    W.Free;
  end;
end;

end.
