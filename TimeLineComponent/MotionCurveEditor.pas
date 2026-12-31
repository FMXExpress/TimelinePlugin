unit MotionCurveEditor;

interface

uses MotionCore;

function EditMotionCurve(var Curve: TMotionCurve): Boolean;

implementation

uses
  System.Classes, System.SysUtils, System.Types, System.Math,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Graphics;

type
  TCurveWindow = class(TForm)
  private
    Draft: TMotionCurve;
    Plot: TPaintBox;
    Readout: TLabel;
    ActiveHandle, PreviousHandle: Integer;
    function GraphRect: TRect;
    function Pixel(X, Y: Double): TPoint;
    procedure UpdatePlot;
    procedure PaintPlot(Sender: TObject);
    procedure ChoosePreset(Sender: TObject);
    procedure StartDragPoint(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure DragPoint(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure FinishDragPoint(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure Setup(const Initial: TMotionCurve);
  end;

procedure TCurveWindow.Setup(const Initial: TMotionCurve);
  procedure AddButton(X, Y, W, ID: Integer; const Title: string);
  var
    B: TButton;
  begin
    B := TButton.Create(Self);
    B.Parent := Self;
    B.SetBounds(X,Y,W,29);
    B.Caption := Title;
    B.Tag := ID;
    case ID of
      -1: begin
        B.Cancel := True;
        B.ModalResult := mrCancel;
      end;
      -2: begin
        B.Default := True;
        B.ModalResult := mrOk;
      end;
    else
      B.OnClick := ChoosePreset;
    end;
  end;
begin
  Caption := 'Custom easing';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  DoubleBuffered := True;
  ClientWidth := 480;
  ClientHeight := 500;
  Draft := Initial;
  Plot := TPaintBox.Create(Self);
  Plot.Parent := Self;
  Plot.SetBounds(12,12,456,350);
  Plot.Cursor := crCross;
  Plot.OnPaint := PaintPlot;
  Plot.OnMouseDown := StartDragPoint;
  Plot.OnMouseMove := DragPoint;
  Plot.OnMouseUp := FinishDragPoint;
  Readout := TLabel.Create(Self);
  Readout.Parent := Self;
  Readout.SetBounds(16,375,448,24);
  AddButton(12,405,108,0,'Linear');
  AddButton(128,405,108,1,'Ease in');
  AddButton(244,405,108,2,'Ease out');
  AddButton(360,405,108,3,'Ease in/out');
  AddButton(244,457,108,-1,'Cancel');
  AddButton(360,457,108,-2,'Apply');
  UpdatePlot;
end;

function TCurveWindow.GraphRect: TRect;
begin
  Result := Rect(48,38,Plot.Width-26,Plot.Height-38);
end;

function TCurveWindow.Pixel(X, Y: Double): TPoint;
var
  R: TRect;
begin
  R := GraphRect;
  Result := Point(R.Left + Round(X*R.Width), R.Bottom - Round(Y*R.Height));
end;

procedure TCurveWindow.UpdatePlot;
begin
  Readout.Caption := Format('Start  (%.3f, %.3f)       End  (%.3f, %.3f)',
    [Draft.X1, Draft.Y1, Draft.X2, Draft.Y2]);
  Plot.Invalidate;
end;

procedure TCurveWindow.PaintPlot(Sender: TObject);
const
  StartColor = $FFCF6D;
  EndColor = $66C8FF;
var
  C: TCanvas;
  R: TRect;
  A, B, P: TPoint;
  I: Integer;
  U, V, W1, W2, W3: Double;
  procedure PaintHandle(const Pt: TPoint; Tint: TColor);
  begin
    C.Pen.Width := 1;
    C.Pen.Color := clWhite;
    C.Brush.Style := bsSolid;
    C.Brush.Color := Tint;
    C.Ellipse(Pt.X-6,Pt.Y-6,Pt.X+7,Pt.Y+7);
  end;
begin
  C := Plot.Canvas;
  R := GraphRect;
  C.Brush.Color := $302922;
  C.FillRect(Plot.ClientRect);
  C.Brush.Style := bsClear;
  C.Font.Color := $DBD5CA;
  C.TextOut(12,9,'Progress');
  C.TextOut(R.Left + 94,9,'Drag either handle to change the easing');
  C.TextOut(8,R.Top-7,'100%');
  C.TextOut(20,R.Bottom-7,'0%');
  C.TextOut(R.Left-6,R.Bottom+12,'0%');
  C.TextOut(R.CenterPoint.X-15,R.Bottom+12,'Time');
  C.TextOut(R.Right-24,R.Bottom+12,'100%');
  C.Pen.Width := 1;
  C.Pen.Color := $514740;
  for I := 0 to 10 do
  begin
    P := Pixel(I/10, I/10);
    C.MoveTo(P.X,R.Top);
    C.LineTo(P.X,R.Bottom);
    C.MoveTo(R.Left,P.Y);
    C.LineTo(R.Right,P.Y);
  end;
  C.Pen.Color := $776C63;
  C.MoveTo(R.Left,R.Bottom);
  C.LineTo(R.Right,R.Top);
  A := Pixel(Draft.X1,Draft.Y1);
  B := Pixel(Draft.X2,Draft.Y2);
  C.Pen.Color := StartColor;
  C.MoveTo(R.Left,R.Bottom);
  C.LineTo(A.X,A.Y);
  C.Pen.Color := EndColor;
  C.MoveTo(R.Right,R.Top);
  C.LineTo(B.X,B.Y);
  C.Pen.Width := 2;
  C.Pen.Color := clWhite;
  C.MoveTo(R.Left,R.Bottom);
  for I := 1 to 200 do
  begin
    U := I / 200;
    V := 1 - U;
    W1 := 3 * V * V * U;
    W2 := 3 * V * U * U;
    W3 := U * U * U;
    P := Pixel(W1*Draft.X1 + W2*Draft.X2 + W3,
      W1*Draft.Y1 + W2*Draft.Y2 + W3);
    C.LineTo(P.X,P.Y);
  end;
  PaintHandle(A,StartColor);
  PaintHandle(B,EndColor);
end;

procedure TCurveWindow.ChoosePreset(Sender: TObject);
  procedure SetPoints(X1,Y1,X2,Y2: Single);
  begin
    Draft.X1 := X1;
    Draft.Y1 := Y1;
    Draft.X2 := X2;
    Draft.Y2 := Y2;
  end;
begin
  case TButton(Sender).Tag of
    0: SetPoints(1/3,1/3,2/3,2/3);
    1: SetPoints(0.42,0,1,1);
    2: SetPoints(0,0,0.58,1);
    3: SetPoints(0.42,0,0.58,1);
  end;
  UpdatePlot;
end;

procedure TCurveWindow.StartDragPoint(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  A, B: TPoint;
  DA, DB: Integer;
begin
  if Button <> mbLeft then Exit;
  A := Pixel(Draft.X1,Draft.Y1);
  B := Pixel(Draft.X2,Draft.Y2);
  DA := Sqr(X-A.X) + Sqr(Y-A.Y);
  DB := Sqr(X-B.X) + Sqr(Y-B.Y);
  ActiveHandle := 0;
  if Min(DA,DB) > 144 then Exit;
  // Alternate ties so coincident handles can always be separated.
  if (DA < DB) or ((DA = DB) and (PreviousHandle <> 1)) then
    ActiveHandle := 1
  else
    ActiveHandle := 2;
  PreviousHandle := ActiveHandle;
end;

procedure TCurveWindow.DragPoint(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  R: TRect;
  U,V: Single;
begin
  if not (ssLeft in Shift) then ActiveHandle := 0;
  if ActiveHandle = 0 then Exit;
  R := GraphRect;
  U := (EnsureRange(X,R.Left,R.Right) - R.Left) / R.Width;
  V := (R.Bottom - EnsureRange(Y,R.Top,R.Bottom)) / R.Height;
  if ActiveHandle = 1 then
  begin
    Draft.X1 := U;
    Draft.Y1 := V;
  end
  else
  begin
    Draft.X2 := U;
    Draft.Y2 := V;
  end;
  UpdatePlot;
end;

procedure TCurveWindow.FinishDragPoint(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbLeft then ActiveHandle := 0;
end;

function EditMotionCurve(var Curve: TMotionCurve): Boolean;
var
  Window: TCurveWindow;
begin
  Window := TCurveWindow.CreateNew(nil);
  try
    Window.Setup(Curve);
    Result := Window.ShowModal = mrOk;
    if Result then Curve := Window.Draft;
  finally
    Window.Free;
  end;
end;

end.
