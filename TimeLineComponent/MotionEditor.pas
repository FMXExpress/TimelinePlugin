unit MotionEditor;

interface

procedure Register;

implementation

uses
  Winapi.Windows, System.Classes, System.Types, System.SysUtils, System.Math,
  System.Diagnostics, System.Generics.Collections, Vcl.Forms, Vcl.Graphics, Vcl.Dialogs,
  Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls, DesignIntf, DesignEditors,
  MotionCore, MotionTimeline, MotionCurveEditor;

const
  LabelWidth = 148;
  RowHeight = 26;

  EaseNames: array[TMotionEase] of string =
    ('Hold', 'Linear', 'Ease in', 'Ease out', 'Ease in/out', 'Custom...');

type
  TPreviewAccess = class(TMotionTarget);

  TEditState = class
    Tracks: TMotionTracks;
    Duration, Row, Frame: Integer;
    constructor Create;
    destructor Destroy; override;
    function Clone: TEditState;
  end;

  THistory = TObjectList<TEditState>;

  TMotionWindow = class(TForm)
  private
    Doc: TEditState;
    UndoList, RedoList: THistory;
    Grid, Stage: TPaintBox;
    Scroll, Rows: TScrollBar;
    Targets, Easing: TComboBox;
    Status: TLabel;
    Onion: TCheckBox;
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
    Zoom: Double;
    FitLeft, FitTop, FitWidth, FitHeight: Double;
    function Channels(First, N: Integer): TMotionChannels;
    procedure SingleCell;
    procedure EditKeys(ID: Integer);
    procedure DropKeys;
    function Editable(First, N: Integer): Boolean;
    procedure CustomEase;
    function Selected: TMotionTrack;
    function CurrentEase: TMotionEase;
    procedure SaveStep;
    procedure Restore(FromList, ToList: THistory);
    procedure RefreshView;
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
  public
    destructor Destroy; override;
  end;

  TMotionComponentEditor = class(TComponentEditor)
    procedure Edit; override;
    function GetVerbCount: Integer; override;
    function GetVerb(Index: Integer): string; override;
    procedure ExecuteVerb(Index: Integer); override;
  end;

constructor TEditState.Create;
begin
  inherited;
  Tracks := TMotionTracks.Create(nil);
end;

destructor TEditState.Destroy;
begin
  Tracks.Free;
  inherited;
end;

function TEditState.Clone: TEditState;
begin
  Result := TEditState.Create;
  Result.Tracks.Assign(Tracks);
  Result.Duration := Duration;
  Result.Row := Row;
  Result.Frame := Frame;
end;

destructor TMotionWindow.Destroy;
begin
  if Assigned(Timer) then Timer.Enabled := False;
  Pending.Free;
  Clip.Free;
  Doc.Free;
  UndoList.Free;
  RedoList.Free;
  inherited;
end;

procedure TMotionWindow.Setup(Line: TMotionTimeline);
var
  I: Integer;
  C: TComponent;
  E: TMotionEase;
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
  Cell := 16;
  Doc := TEditState.Create;
  Doc.Tracks.Assign(Line.Tracks);
  Doc.Duration := Line.FrameCount;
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
  for I := 0 to Line.Owner.ComponentCount - 1 do
  begin
    C := Line.Owner.Components[I];
    if (C is TMotionTarget) and (C.Name <> '') then
      Targets.Items.AddObject(C.Name, C);
  end;
  if Targets.Items.Count > 0 then Targets.ItemIndex := 0;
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
  Footer := Strip(alBottom, 40);
  Status := TLabel.Create(Self);
  Status.Parent := Footer;
  Status.AutoSize := False;
  Status.SetBounds(10,12,440,20);
  Onion := TCheckBox.Create(Self);
  Onion.Parent := Footer;
  Onion.SetBounds(550,9,130,23);
  Onion.Caption := 'Onion skin';
  Onion.OnClick := RefreshPaint;
  Button(Footer,680,88,10,'Edit pose');
  Button(Footer,776,88,0,'Cancel',mrCancel);
  Button(Footer,870,92,0,'Apply',mrOk);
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
  Grid := Surface(Panel, PaintGrid);
  Stage := Surface(Self, PaintStage);
  Grid.ShowHint := True;
  Grid.Hint := 'Shift+drag selects keys. Drag a key to move, Ctrl+drag to copy. Ctrl+C/X/V edits key blocks.';
  Scroll.OnChange := RefreshPaint;
  Rows.OnChange := RefreshPaint;
  Timer := TTimer.Create(Self);
  Timer.Enabled := False;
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
  I := Selected.Channel.Find(Doc.Frame);
  if I >= 0 then Result := Selected.Channel[I].Ease;
end;

function TMotionWindow.Channels(First, N: Integer): TMotionChannels;
var
  I: Integer;
begin
  Result := nil;
  if (First < 0) or (First + N > Doc.Tracks.Count) then Exit;
  SetLength(Result, N);
  for I := 0 to N - 1 do Result[I] := Doc.Tracks[First + I].Channel;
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
  for I := First to First + N - 1 do
    if Doc.Tracks[I].Locked then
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
  Timer.Enabled := False;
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
  Timer.Enabled := False;
  if not Drag then FitWidth := 0;
  UndoList.Add(Doc.Clone);
  if UndoList.Count > 64 then UndoList.Delete(0);
  RedoList.Clear;
end;

procedure TMotionWindow.Restore(FromList, ToList: THistory);
begin
  if FromList.Count = 0 then Exit;
  FitWidth := 0;
  ToList.Add(Doc);
  Doc := FromList.Extract(FromList.Last);
end;

procedure TMotionWindow.RefreshPaint(Sender: TObject);
begin
  Grid.Invalidate;
  Stage.Invalidate;
end;

procedure TMotionWindow.RefreshView;
var
  N: Integer;
begin
  Scroll.Max := Doc.Duration - 1;
  Rows.Max := Max(0, Doc.Tracks.Count - 1);
  N := Max(1, (Grid.Width - LabelWidth) div Cell);
  if (Doc.Frame < Scroll.Position) or (Doc.Frame >= Scroll.Position + N) then
    Scroll.Position := Max(0, Doc.Frame - N div 2);
  if (Doc.Row < Rows.Position) or (Doc.Row >= Rows.Position + Grid.Height div RowHeight - 1) then
    Rows.Position := Doc.Row;
  Easing.Enabled := (Selected <> nil) and not Selected.Locked and (Selected.Channel.Find(Doc.Frame) >= 0);
  Easing.ItemIndex := Ord(CurrentEase);
  Status.Caption := Format('Frame %d / %d     %d fps     %.2f s     Shift+drag selects keys',
    [Doc.Frame + 1, Doc.Duration, FPS, Doc.Frame / FPS]);
  RefreshPaint(nil);
end;

procedure TMotionWindow.ActionClick(Sender: TObject);
var
  ID: Integer;
  T: TMotionTrack;
  P: TMotionPose;
  Values: TArray<string>;
  NewName: string;
  Dest: Integer;
begin
  ID := TComponent(Sender).Tag;
  if ID in [5,11,12,13] then
  begin
    Timer.Enabled := False;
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
    StartFrame := Doc.Frame;
    Clock := TStopwatch.StartNew;
    Timer.Enabled := not Timer.Enabled;
    Exit;
  end;
  Timer.Enabled := False;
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
      P := T.Channel.Sample(Doc.Frame);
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
      T.Channel.Put(Doc.Frame, P, CurrentEase);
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
  Timer.Enabled := False;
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
  if Targets.DroppedDown or Easing.DroppedDown then Exit;
  if (Shift = []) and ((Key = VK_HOME) or (Key = VK_END) or
     (Key = VK_OEM_COMMA) or (Key = VK_OEM_PERIOD)) then
  begin
    Timer.Enabled := False;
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

procedure TMotionWindow.Tick(Sender: TObject);
begin
  Doc.Frame := (StartFrame + Clock.ElapsedMilliseconds * FPS div 1000) mod Doc.Duration;
  SingleCell;
  RefreshView;
end;

procedure TMotionWindow.PaintGrid(Sender: TObject);
var
  C: TCanvas;
  I, F, X, Y, K, First, Last, R: Integer;
  A: TMotionChannel;
  Title: string;
begin
  C := Grid.Canvas;
  C.Brush.Color := $302922;
  C.FillRect(Grid.ClientRect);
  C.Font.Color := clWhite;
  First := Scroll.Position;
  Last := Min(Doc.Duration - 1, First + (Grid.Width - LabelWidth) div Cell);
  C.TextOut(8, 5, 'TRACKS');
  for F := First to Last do
    if (F = 0) or ((F + 1) mod 5 = 0) then
      C.TextOut(LabelWidth + (F - First) * Cell + 2, 5, IntToStr(F + 1));
  for I := Rows.Position to Min(Doc.Tracks.Count - 1, Rows.Position + Grid.Height div RowHeight) do
  begin
    Y := (I - Rows.Position + 1) * RowHeight;
    C.Brush.Color := $403831;
    if I = Doc.Row then C.Brush.Color := $946031;
    Title := Doc.Tracks[I].DisplayName;
    if Doc.Tracks[I].Hidden then Title := '[off] ' + Title;
    if Doc.Tracks[I].Locked then Title := '[lock] ' + Title;
    C.TextRect(Rect(0,Y,LabelWidth-1,Y+RowHeight-1), 8, Y+5, Title);
    A := Doc.Tracks[I].Channel;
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
        C.Ellipse(X+4,Y+9,X+13,Y+18);
      end;
    end;
  end;
  if (Doc.Frame < First) or (Doc.Frame > Last) then Exit;
  R := LabelWidth + (Doc.Frame - First) * Cell;
  C.Brush.Color := $5646F4;
  C.FillRect(Rect(R,0,R+Cell,4));
  C.FillRect(Rect(R,4,R+2,Grid.Height));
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
  begin
    FitLeft := 0;
    FitTop := 0;
    RightEdge := 640;
    BottomEdge := 360;
    for Row := 0 to Doc.Tracks.Count - 1 do
    begin
      T := Doc.Tracks[Row];
      if T.Hidden or (T.Target = nil) then Continue;
      A := T.Channel;
      for J := 0 to A.Count - 1 do
      begin
        K := A[J];
        P := K.Pose;
        if not P.Visible then Continue;
        W := T.Target.Width * P.ScaleX;
        H := T.Target.Height * P.ScaleY;
        // Bound both ends of a rotation tween with circles. This also
        // encloses intermediate angles without visiting every frame.
        Rotates := (P.Angle <> 0) or
          ((J > 0) and (A[J-1].Ease <> meHold) and (A[J-1].Pose.Angle <> 0)) or
          ((J+1 < A.Count) and (K.Ease <> meHold) and (A[J+1].Pose.Angle <> 0));
        if Rotates then
        begin
          CX := W * TPreviewAccess(T.Target).RotationCenter.X;
          CY := H * TPreviewAccess(T.Target).RotationCenter.Y;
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
    FitWidth := RightEdge - FitLeft;
    FitHeight := BottomEdge - FitTop;
  end;

  procedure Outline(Index, Frame: Integer; Color: TColor);
  var
    P: TMotionPose;
    Target: TMotionTarget;
    Corners: array[0..3] of TPoint;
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
    if Doc.Tracks[Index].Hidden then Exit;
    Target := Doc.Tracks[Index].Target;
    if Target = nil then Exit;
    P := Doc.Tracks[Index].Channel.Sample(Frame);
    if not P.Visible then Exit;
    W := Target.Width * P.ScaleX;
    H := Target.Height * P.ScaleY;
    CX := W * TPreviewAccess(Target).RotationCenter.X;
    CY := H * TPreviewAccess(Target).RotationCenter.Y;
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
    end;
    C.Brush.Style := bsSolid;
  end;
begin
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
      Outline(I,Doc.Frame-1,$8079DF);
      Outline(I,Doc.Frame+1,$E6AF67);
    end;
  for I := 0 to Doc.Tracks.Count - 1 do
    if I <> Doc.Row then Outline(I,Doc.Frame,$DBD5CA);
  if Selected <> nil then Outline(Doc.Row,Doc.Frame,$64C9FF);
end;

procedure TMotionWindow.Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
var
  R,F: Integer;
begin
  if Button <> mbLeft then Exit;
  FreeAndNil(Pending);
  Timer.Enabled := False;
  Drag := False;
  Scrub := False;
  if Sender = Grid then
  begin
    R := Rows.Position + Y div RowHeight - 1;
    F := EnsureRange(Scroll.Position + (X - LabelWidth) div Cell, 0, Doc.Duration - 1);
    if (Y >= RowHeight) and (R < Doc.Tracks.Count) and (X >= LabelWidth) then
    begin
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
      if Selected.Channel.HasKey(F) then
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
    StartPose := Selected.Channel.Sample(Doc.Frame);
    if not StartPose.Visible then Exit;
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
    if Selecting then
    begin
      R := EnsureRange(Rows.Position + Y div RowHeight - 1, 0, Doc.Tracks.Count - 1);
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
    if not SavedDrag then
    begin
      SaveStep;
      SavedDrag := True;
    end;
    P := StartPose;
    P.X := P.X + (X - Origin.X) / Zoom;
    P.Y := P.Y + (Y - Origin.Y) / Zoom;
    Selected.Channel.Put(Doc.Frame, P, CurrentEase);
  end
  else Exit;
  RefreshView;
end;

procedure TMotionWindow.Up(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
begin
  if Button <> mbLeft then Exit;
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

procedure TMotionComponentEditor.Edit;
var
  W: TMotionWindow;
  Line: TMotionTimeline;
begin
  Line := Component as TMotionTimeline;
  W := TMotionWindow.CreateNew(nil);
  try
    W.Setup(Line);
    if W.ShowModal = mrOk then
    begin
      Line.Tracks := W.Doc.Tracks;
      Line.FrameCount := W.Doc.Duration;
      Designer.Modified;
    end;
  finally
    W.Free;
  end;
end;

function TMotionComponentEditor.GetVerbCount: Integer;
begin
  Result := 1;
end;

function TMotionComponentEditor.GetVerb(Index: Integer): string;
begin
  Result := 'Edit motion timeline...';
end;

procedure TMotionComponentEditor.ExecuteVerb(Index: Integer);
begin
  Edit;
end;

procedure Register;
begin
  RegisterComponents('xComponent', [TMotionTimeline]);
  RegisterComponentEditor(TMotionTimeline, TMotionComponentEditor);
end;

end.
