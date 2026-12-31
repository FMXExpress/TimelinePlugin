unit MotionEditor;

interface

procedure Register;

implementation

uses
  Winapi.Windows, System.Classes, System.Types, System.SysUtils, System.Math,
  System.Diagnostics, System.Generics.Collections, Vcl.Forms, Vcl.Graphics, Vcl.Dialogs,
  Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls, DesignIntf, DesignEditors,
  MotionCore, MotionTimeline;

const
  LabelWidth = 148;
  RowHeight = 26;
  Cell = 16;
  EaseNames: array[TMotionEase] of string =
    ('Hold', 'Linear', 'Ease in', 'Ease out', 'Ease in/out');

type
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
    StartPose: TMotionPose;
    Zoom: Double;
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
  Doc := TEditState.Create;
  Doc.Tracks.Assign(Line.Tracks);
  Doc.Duration := Line.FrameCount;
  FPS := Line.FPS;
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
  Button(Bar,474,76,5,'Clear key');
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
  Footer := Strip(alBottom, 40);
  Status := TLabel.Create(Self);
  Status.Parent := Footer;
  Status.SetBounds(10,12,500,20);
  Onion := TCheckBox.Create(Self);
  Onion.Parent := Footer;
  Onion.SetBounds(550,9,130,23);
  Onion.Caption := 'Onion skin';
  Onion.OnClick := RefreshPaint;
  Button(Footer,680,88,10,'Edit pose');
  Button(Footer,776,88,0,'Cancel',mrCancel);
  Button(Footer,870,92,0,'Apply',mrOk);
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

procedure TMotionWindow.SaveStep;
begin
  Timer.Enabled := False;
  UndoList.Add(Doc.Clone);
  if UndoList.Count > 64 then UndoList.Delete(0);
  RedoList.Clear;
end;

procedure TMotionWindow.Restore(FromList, ToList: THistory);
begin
  if FromList.Count = 0 then Exit;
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
  Easing.ItemIndex := Ord(CurrentEase);
  Status.Caption := Format('Frame %d / %d     %d fps     %.2f s     Drag in the outline preview to set a key',
    [Doc.Frame + 1, Doc.Duration, FPS, Doc.Frame / FPS]);
  RefreshPaint(nil);
end;

procedure TMotionWindow.ActionClick(Sender: TObject);
var
  ID: Integer;
  T: TMotionTrack;
  P: TMotionPose;
  Values: TArray<string>;
begin
  ID := TComponent(Sender).Tag;
  if ID = 8 then
  begin
    StartFrame := Doc.Frame;
    Clock := TStopwatch.StartNew;
    Timer.Enabled := not Timer.Enabled;
    Exit;
  end;
  Timer.Enabled := False;
  T := Selected;
  if (T = nil) and (ID in [2,3,4,5,9,10]) then Exit;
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
    5: begin
      SaveStep;
      T.Channel.Remove(Doc.Frame);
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
  if Drag or Scrub then Exit;
  if Shift = [ssCtrl] then
    case Key of
      Ord('Z'): ID := 6;
      Ord('Y'): ID := 7;
    else Exit end
  else if Shift = [] then
    case Key of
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
    Title := '(unbound)';
    if Assigned(Doc.Tracks[I].Target) then Title := Doc.Tracks[I].Target.Name;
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
var
  C: TCanvas;
  I: Integer;
  T: TMotionTrack;
  W,H: Double;
  procedure Outline(Index, Frame: Integer; Color: TColor);
  var
    P: TMotionPose;
    Target: TMotionTarget;
    X,Y,DX,DY: Integer;
  begin
    if (Frame < 0) or (Frame >= Doc.Duration) then Exit;
    Target := Doc.Tracks[Index].Target;
    if Target = nil then Exit;
    P := Doc.Tracks[Index].Channel.Sample(Frame);
    if not P.Visible then Exit;
    X := 16 + Round(P.X * Zoom);
    Y := 16 + Round(P.Y * Zoom);
    DX := Max(2, Round(Target.Width * Abs(P.ScaleX) * Zoom));
    DY := Max(2, Round(Target.Height * Abs(P.ScaleY) * Zoom));
    C.Pen.Color := Color;
    C.Brush.Style := bsClear;
    C.Rectangle(X,Y,X+DX,Y+DY);
    C.Font.Color := Color;
    C.TextOut(X+3,Y+3,Target.Name);
    C.Brush.Style := bsSolid;
  end;
begin
  C := Stage.Canvas;
  C.Brush.Color := $211C19;
  C.FillRect(Stage.ClientRect);
  W := 640;
  H := 360;
  for I := 0 to Doc.Tracks.Count - 1 do
  begin
    T := Doc.Tracks[I];
    if T.Target = nil then Continue;
    W := Max(W, T.Target.Position.X + T.Target.Width + 20);
    H := Max(H, T.Target.Position.Y + T.Target.Height + 20);
  end;
  Zoom := Max(0.01, Min((Stage.Width - 32) / W, (Stage.Height - 32) / H));
  C.Brush.Color := $332B25;
  C.FillRect(Rect(16,16,16+Round(W*Zoom),16+Round(H*Zoom)));
  if Doc.Tracks.Count = 0 then
  begin
    C.Font.Color := clWhite;
    C.TextOut(32,32,'Choose a control above and click + Track.');
  end;
  for I := 0 to Doc.Tracks.Count - 1 do
  begin
    if Onion.Checked then
    begin
      Outline(I,Doc.Frame-1,$8079DF);
      Outline(I,Doc.Frame+1,$E6AF67);
    end;
    if I = Doc.Row then Outline(I,Doc.Frame,$64C9FF)
    else Outline(I,Doc.Frame,$DBD5CA);
  end;
end;

procedure TMotionWindow.Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
var
  R: Integer;
begin
  if Button <> mbLeft then Exit;
  Timer.Enabled := False;
  Drag := False;
  Scrub := False;
  if Sender = Grid then
  begin
    R := Rows.Position + Y div RowHeight - 1;
    if (Y >= RowHeight) and (R < Doc.Tracks.Count) then Doc.Row := R;
    Scrub := X >= LabelWidth;
    if Scrub then MovePointer(Sender,Shift,X,Y) else RefreshView;
  end
  else if (Selected <> nil) and (Selected.Target <> nil) and (Zoom > 0) then
  begin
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
begin
  if not (ssLeft in Shift) then
  begin
    Drag := False;
    Scrub := False;
    Exit;
  end;
  if Scrub and (Sender = Grid) then
    Doc.Frame := EnsureRange(Scroll.Position + (X - LabelWidth) div Cell, 0, Doc.Duration - 1)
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
  Drag := False;
  Scrub := False;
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
