unit MotionGraph;

interface

uses MotionCore;

// Channel belongs to the caller and must be a disposable editing copy.
function EditMotionGraph(Channel: TMotionChannel; Duration,Frame: Integer): Boolean;

implementation

uses
  System.Classes, System.SysUtils, System.Types, System.UITypes, System.Math,
  Vcl.Forms, Vcl.Graphics, Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls;

type
  TGraphWindow = class(TForm)
  private
    Draft: TMotionChannel;
    Keys: TArray<Integer>;
    LastFrame, Selected, Field, StartY: Integer;
    LowY, HighY, StartValue: Double;
    Dragging, Changed: Boolean;
    Selector: TComboBox;
    ValueEdit: TEdit;
    KeyLabel, HintLabel: TLabel;
    Plot: TPaintBox;
    PrevKey, NextKey: TButton;
    function BoundsOfPlot: TRect;
    function ReadValue(const Pose: TMotionPose): Double;
    function Pixel(F: Integer; V: Double): TPoint;
    function KeyPoint(Index: Integer): TPoint;
    procedure WriteValue(V: Single);
    procedure Fit;
    procedure RefreshKey;
    function CommitEntry: Boolean;
    procedure ChangeField(Sender: TObject);
    procedure Navigate(Sender: TObject);
    procedure PaintGraph(Sender: TObject);
    procedure Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure MoveKey(Sender: TObject; Shift: TShiftState; X,Y: Integer);
    procedure Up(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure Setup(Channel: TMotionChannel; Duration,Frame: Integer);
  end;

function TGraphWindow.BoundsOfPlot: TRect;
begin
  Result := Rect(92,20,Plot.Width-40,Plot.Height-34);
end;

function TGraphWindow.ReadValue(const Pose: TMotionPose): Double;
begin
  case Field of
    0: Result := Pose.X;
    1: Result := Pose.Y;
    2: Result := Pose.ScaleX;
    3: Result := Pose.ScaleY;
    4: Result := Pose.Angle;
  else
    Result := Pose.Opacity;
  end;
end;

function TGraphWindow.Pixel(F: Integer; V: Double): TPoint;
var
  R: TRect;
begin
  R := BoundsOfPlot;
  Result.X := R.Left+Round((F/Max(1,LastFrame))*R.Width);
  Result.Y := R.Bottom-Round(EnsureRange((V-LowY)/(HighY-LowY),0.0,1.0)*R.Height);
end;

function TGraphWindow.KeyPoint(Index: Integer): TPoint;
var
  K: TMotionKey;
begin
  K := Draft[Keys[Index]];
  Result := Pixel(K.Frame,ReadValue(K.Pose));
end;

procedure TGraphWindow.WriteValue(V: Single);
var
  K: TMotionKey;
begin
  K := Draft[Keys[Selected]];
  if ReadValue(K.Pose) = V then Exit;
  case Field of
    0: K.Pose.X := V;
    1: K.Pose.Y := V;
    2: K.Pose.ScaleX := V;
    3: K.Pose.ScaleY := V;
    4: K.Pose.Angle := V;
    5: K.Pose.Opacity := V;
  end;
  // Replacing the same frame in MotionCore retains its custom ease and bend.
  Draft.Put(K.Frame,K.Pose,K.Ease);
  Changed := True;
end;

procedure TGraphWindow.Fit;
var
  I,N: Integer;
  Margin: Double;
  procedure IncludePose(const P: TMotionPose);
  var
    V: Double;
  begin
    if not P.Visible then Exit;
    V := ReadValue(P);
    LowY := Min(LowY,V);
    HighY := Max(HighY,V);
  end;
begin
  if Field=5 then
  begin
    LowY := 0;
    HighY := 1;
    Exit;
  end;
  LowY := ReadValue(Draft[Keys[0]].Pose);
  HighY := LowY;
  for I := 1 to High(Keys) do IncludePose(Draft[Keys[I]].Pose);
  // Include path bends, which can extend beyond both endpoint positions.
  N := Max(1,Min(LastFrame,BoundsOfPlot.Width));
  for I := 0 to N do IncludePose(Draft.Sample(Round((I/N)*LastFrame)));
  Margin := (HighY-LowY)*0.15;
  if Field in [2,3] then Margin := Max(Margin,0.5)
  else Margin := Max(Margin,10.0);
  LowY := LowY-Margin;
  HighY := HighY+Margin;
end;

procedure TGraphWindow.RefreshKey;
var
  K: TMotionKey;
begin
  K := Draft[Keys[Selected]];
  KeyLabel.Caption := Format('Frame %d',[K.Frame+1]);
  ValueEdit.Text := FloatToStr(ReadValue(K.Pose));
  PrevKey.Enabled := Selected>0;
  NextKey.Enabled := Selected<High(Keys);
  HintLabel.Caption := 'Drag a key vertically or enter a value. All properties share key times.';
  Plot.Invalidate;
end;

function TGraphWindow.CommitEntry: Boolean;
var
  V: Double;
begin
  if ValueEdit.Text = FloatToStr(ReadValue(Draft[Keys[Selected]].Pose)) then Exit(True);
  Result := TryStrToFloat(Trim(ValueEdit.Text),V) and not IsNan(V) and
    not IsInfinite(V) and (Abs(V) <= 3.4E38);
  if Result and (Field=5) then Result := (V>=0) and (V<=1);
  if not Result then
  begin
    if Field=5 then HintLabel.Caption := 'Enter an opacity from 0 to 1.'
    else HintLabel.Caption := 'Enter a finite numeric value.';
    ValueEdit.SetFocus;
    ValueEdit.SelectAll;
    Exit;
  end;
  WriteValue(V);
  Fit;
  RefreshKey;
end;

procedure TGraphWindow.ChangeField(Sender: TObject);
begin
  if not CommitEntry then
  begin
    Selector.ItemIndex := Field;
    Exit;
  end;
  Field := Selector.ItemIndex;
  Fit;
  RefreshKey;
end;

procedure TGraphWindow.Navigate(Sender: TObject);
begin
  if not CommitEntry then Exit;
  case TButton(Sender).Tag of
    -1: Selected := Max(0,Selected-1);
     1: Selected := Min(High(Keys),Selected+1);
     2: ModalResult := mrOk;
  end;
  RefreshKey;
end;

procedure TGraphWindow.PaintGraph(Sender: TObject);
var
  C: TCanvas;
  I,N,F,LastIndex,Index: Integer;
  P: TPoint;
  Pose: TMotionPose;
  R: TRect;
  V: Double;
  S: string;
  Connect: Boolean;
  procedure Marker(K,Size: Integer; Color: TColor);
  var
    A: TPoint;
  begin
    A := KeyPoint(K);
    C.Brush.Color := Color;
    C.Ellipse(A.X-Size,A.Y-Size,A.X+Size+1,A.Y+Size+1);
  end;
begin
  C := Plot.Canvas;
  R := BoundsOfPlot;
  C.Brush.Style := bsSolid;
  C.Brush.Color := $302922;
  C.FillRect(Plot.ClientRect);
  C.Brush.Style := bsClear;
  C.Font.Color := $DBD5CA;
  C.Pen.Width := 1;
  C.Pen.Color := $514740;
  for I := 0 to 5 do
  begin
    V := LowY+(HighY-LowY)*I/5;
    P := Pixel(0,V);
    C.MoveTo(R.Left,P.Y);
    C.LineTo(R.Right,P.Y);
    S := FloatToStrF(V,ffGeneral,6,0);
    C.TextOut(R.Left-C.TextWidth(S)-9,P.Y-7,S);
  end;
  N := Max(1,Min(LastFrame,6));
  for I := 0 to N do
  begin
    if I>LastFrame then Break;
    F := Round((I/N)*LastFrame);
    P := Pixel(F,LowY);
    C.MoveTo(P.X,R.Top);
    C.LineTo(P.X,R.Bottom);
    S := IntToStr(F+1);
    C.TextOut(P.X-C.TextWidth(S) div 2,R.Bottom+10,S);
  end;
  P := KeyPoint(Selected);
  C.Pen.Color := $77BCF9;
  C.MoveTo(P.X,R.Top);
  C.LineTo(P.X,R.Bottom);
  C.Pen.Width := 2;
  C.Pen.Color := $C5DB63;
  Connect := False;
  LastIndex := -1;
  N := Max(1,Min(LastFrame,R.Width));
  for I := 0 to N do
  begin
    F := Round((I/N)*LastFrame);
    Pose := Draft.Sample(F);
    Index := Draft.Find(F);
    if Pose.Visible then
    begin
      P := Pixel(F,ReadValue(Pose));
      if Connect and (Index<=LastIndex+1) then C.LineTo(P.X,P.Y)
      else C.MoveTo(P.X,P.Y);
    end;
    LastIndex := Index;
    Connect := Pose.Visible;
  end;
  C.Pen.Width := 1;
  C.Pen.Color := $302922;
  C.Brush.Style := bsSolid;
  for I := 0 to High(Keys) do
    if I<>Selected then Marker(I,4,$C5DB63);
  C.Pen.Color := clWhite;
  Marker(Selected,6,$77BCF9);
end;

procedure TGraphWindow.Down(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X,Y: Integer);
var
  I,Best,D,Hit: Integer;
  P: TPoint;
begin
  Dragging := False;
  if (Button<>mbLeft) or not CommitEntry then Exit;
  Hit := -1;
  Best := 101;
  for I := 0 to High(Keys) do
  begin
    P := KeyPoint(I);
    D := Sqr(P.X-X)+Sqr(P.Y-Y);
    if D<Best then
    begin
      Best := D;
      Hit := I;
    end;
  end;
  if Hit<0 then Exit;
  Selected := Hit;
  StartY := Y;
  StartValue := ReadValue(Draft[Keys[Selected]].Pose);
  Dragging := True;
  RefreshKey;
end;

procedure TGraphWindow.MoveKey(Sender: TObject; Shift: TShiftState; X,Y: Integer);
var
  V: Double;
begin
  if not (ssLeft in Shift) then Dragging := False;
  if not Dragging then Exit;
  V := StartValue+(StartY-Y)*(HighY-LowY)/BoundsOfPlot.Height;
  WriteValue(EnsureRange(V,LowY,HighY));
  RefreshKey;
end;

procedure TGraphWindow.Up(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X,Y: Integer);
begin
  if (Button<>mbLeft) or not Dragging then Exit;
  Dragging := False;
  Fit;
  RefreshKey;
end;

procedure TGraphWindow.Setup(Channel: TMotionChannel; Duration,Frame: Integer);
var
  I,N: Integer;
  B: TButton;
  function AddButton(const ID,Title: string; X,Y,W,Action: Integer): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Name := ID;
    Result.Parent := Self;
    Result.Caption := Title;
    Result.SetBounds(X,Y,W,28);
    Result.Tag := Action;
    Result.OnClick := Navigate;
  end;
begin
  Draft := Channel;
  LastFrame := Duration-1;
  SetLength(Keys,Draft.Count);
  N := 0;
  for I := 0 to Draft.Count-1 do
  begin
    if Draft[I].Frame>LastFrame then Break;
    if not Draft[I].Pose.Visible then Continue;
    Keys[N] := I;
    if Draft[I].Frame<=Frame then Selected := N;
    Inc(N);
  end;
  SetLength(Keys,N);
  if N=0 then Exit;
  Caption := 'Property graph';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  DoubleBuffered := True;
  ClientWidth := 720;
  ClientHeight := 446;
  Selector := TComboBox.Create(Self);
  Selector.Name := 'GraphProperty';
  Selector.Parent := Self;
  Selector.Style := csDropDownList;
  Selector.SetBounds(14,14,143,26);
  Selector.Items.Add('X position');
  Selector.Items.Add('Y position');
  Selector.Items.Add('Scale X');
  Selector.Items.Add('Scale Y');
  Selector.Items.Add('Angle (degrees)');
  Selector.Items.Add('Opacity');
  Selector.ItemIndex := 0;
  Selector.OnChange := ChangeField;
  PrevKey := AddButton('GraphPrevious','Previous',172,12,82,-1);
  NextKey := AddButton('GraphNext','Next',260,12,73,1);
  KeyLabel := TLabel.Create(Self);
  KeyLabel.Parent := Self;
  KeyLabel.SetBounds(352,18,110,23);
  ValueEdit := TEdit.Create(Self);
  ValueEdit.Name := 'GraphValue';
  ValueEdit.Parent := Self;
  ValueEdit.SetBounds(464,14,158,26);
  AddButton('GraphSet','Set',630,12,76,0).Default := True;
  Plot := TPaintBox.Create(Self);
  Plot.Name := 'GraphPlot';
  Plot.Parent := Self;
  Plot.SetBounds(14,54,692,320);
  Plot.Cursor := crCross;
  Plot.OnPaint := PaintGraph;
  Plot.OnMouseDown := Down;
  Plot.OnMouseMove := MoveKey;
  Plot.OnMouseUp := Up;
  HintLabel := TLabel.Create(Self);
  HintLabel.Parent := Self;
  HintLabel.SetBounds(14,398,490,24);
  B := AddButton('GraphCancel','Cancel',510,392,94,0);
  B.OnClick := nil;
  B.Cancel := True;
  B.ModalResult := mrCancel;
  AddButton('GraphApply','Apply',612,392,94,2);
  Fit;
  RefreshKey;
end;

function EditMotionGraph(Channel: TMotionChannel; Duration,Frame: Integer): Boolean;
var
  Window: TGraphWindow;
begin
  Result := False;
  if (Channel=nil) or (Duration<1) or (Channel.Count=0) then Exit;
  Window := TGraphWindow.CreateNew(nil);
  try
    Window.Setup(Channel,Duration,Frame);
    if Length(Window.Keys)>0 then
      Result := (Window.ShowModal=mrOk) and Window.Changed;
  finally
    Window.Free;
  end;
end;

end.
