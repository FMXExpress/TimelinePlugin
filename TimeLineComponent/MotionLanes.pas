unit MotionLanes;

interface

uses
  System.Classes, Vcl.Controls, Vcl.ExtCtrls, MotionProperties;

type
  // Actions are 0 select, 1 edit, 2 move, 3 copy and 4 delete.
  TMotionLaneEdit = procedure(Sender: TObject; Field, FromFrame, ToFrame,
    Action: Integer) of object;

  TMotionLanes = class(TPaintBox)
  private
    FOnEdit: TMotionLaneEdit;
    FKeys: TMotionProperties;
    FEncoded: string;
    FFirst, FCell, FFrame, FDuration: Integer;
    FField, FOrigin, FDrop: Integer;
    FReadOnly, FCopy, FKeyDrag: Boolean;
    function FrameAt(X: Integer): Integer;
    function CanDrop(Frame: Integer): Boolean;
    procedure Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure MovePointer(Sender: TObject; Shift: TShiftState; X,Y: Integer);
    procedure Up(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Bind(const Encoded: string; First, Cell, Frame, Duration: Integer;
      ReadOnly: Boolean);
    property OnEdit: TMotionLaneEdit read FOnEdit write FOnEdit;
  end;

implementation

uses
  System.SysUtils, System.Math, System.Types, Vcl.Graphics;

const
  NameWidth = 148;
  LaneNames: array[0..5] of string =
    ('X position','Y position','Scale X','Scale Y','Angle','Opacity');
  Ink: array[0..5] of TColor =
    ($94AFFA,$98D3F8,$B1DA83,$E3D967,$FFBC95,$EBAFD9);

constructor TMotionLanes.Create(AOwner: TComponent);
begin
  inherited;
  Height := 132;
  FKeys := TMotionProperties.Create('');
  FOrigin := -1;
  FDrop := -1;
  FCell := 16;
  ShowHint := True;
  Hint := 'Double-click to set a key. Drag to move, Ctrl+drag to copy. Right-click a key to remove it.';
  OnMouseDown := Down;
  OnMouseMove := MovePointer;
  OnMouseUp := Up;
end;

destructor TMotionLanes.Destroy;
begin
  FKeys.Free;
  inherited;
end;

procedure TMotionLanes.Bind(const Encoded: string; First,Cell,Frame,Duration: Integer;
  ReadOnly: Boolean);
var
  NewKeys: TMotionProperties;
begin
  First := Max(0,First);
  Cell := Max(1,Cell);
  Duration := Max(0,Duration);
  if (FEncoded<>Encoded) or (FFirst<>First) or (FCell<>Cell) or
     (FDuration<>Duration) or (FReadOnly<>ReadOnly) then
  begin
    FOrigin := -1;
    FDrop := -1;
    FKeyDrag := False;
  end;
  // The editor may replace its draft during any OnEdit callback. Cache only
  // the encoded contents, never a pointer to the selected track.
  if Encoded<>FEncoded then
  begin
    NewKeys := TMotionProperties.Create(Encoded);
    FKeys.Free;
    FKeys := NewKeys;
    FEncoded := Encoded;
  end;
  FFirst := First;
  FCell := Cell;
  FFrame := Frame;
  FDuration := Duration;
  FReadOnly := ReadOnly;
  Invalidate;
end;

function TMotionLanes.FrameAt(X: Integer): Integer;
begin
  Result := -1;
  if (X<NameWidth) or (X>=Width) then Exit;
  Result := FFirst+(X-NameWidth) div FCell;
  if Result>=FDuration then Result := -1;
end;

function TMotionLanes.CanDrop(Frame: Integer): Boolean;
begin
  Result := FKeyDrag and not FReadOnly and (Frame>=0) and (Frame<FDuration)
    and (Frame<>FOrigin) and not FKeys.HasKey(FField,Frame);
end;

procedure TMotionLanes.Down(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X,Y: Integer);
var
  F: Integer;
begin
  FOrigin := -1;
  FDrop := -1;
  FKeyDrag := False;
  if (Y<0) or (Y>=Height) or not Assigned(FOnEdit) then Exit;
  F := FrameAt(X);
  if F<0 then Exit;
  FField := (Y*6) div Height;
  Invalidate;
  if Button=mbRight then
  begin
    if not FReadOnly and FKeys.HasKey(FField,F) then FOnEdit(Self,FField,F,F,4);
    Exit;
  end;
  if Button<>mbLeft then Exit;
  if (ssDouble in Shift) and not FReadOnly then
  begin
    FOnEdit(Self,FField,F,F,1);
    Exit;
  end;
  FOrigin := F;
  FDrop := F;
  FCopy := ssCtrl in Shift;
  FKeyDrag := not FReadOnly and FKeys.HasKey(FField,F);
  FOnEdit(Self,FField,F,F,0);
end;

procedure TMotionLanes.MovePointer(Sender: TObject; Shift: TShiftState; X,Y: Integer);
var
  F: Integer;
begin
  if not (ssLeft in Shift) then
  begin
    if FOrigin>=0 then Invalidate;
    FOrigin := -1;
    FKeyDrag := False;
    Exit;
  end;
  if FOrigin<0 then Exit;
  F := FrameAt(X);
  if (Y<0) or (Y>=Height) then F := -1;
  if F=FDrop then Exit;
  FDrop := F;
  Invalidate;
  if not FKeyDrag and (F>=0) and Assigned(FOnEdit) then FOnEdit(Self,FField,F,F,0);
end;

procedure TMotionLanes.Up(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X,Y: Integer);
var
  Origin, F, Action: Integer;
  Commit: Boolean;
begin
  if Button<>mbLeft then Exit;
  F := FrameAt(X);
  Origin := FOrigin;
  Commit := (Origin>=0) and (Y>=0) and (Y<Height) and CanDrop(F);
  if FCopy then Action := 3 else Action := 2;
  FOrigin := -1;
  FDrop := -1;
  FKeyDrag := False;
  Invalidate;
  if Commit and Assigned(FOnEdit) then FOnEdit(Self,FField,Origin,F,Action);
end;

procedure TMotionLanes.Paint;
var
  C: TCanvas;
  Last,Field,I,F,X,Y,BottomY,FirstKey,AfterKey: Integer;
  Color: TColor;
  LowV,HighV,V: Double;
  S: string;

  function Center(Frame: Integer): Integer;
  begin
    Result := NameWidth+(Frame-FFirst)*FCell+FCell div 2;
  end;

  function GraphY(Frame: Integer): Integer;
  begin
    if HighV=LowV then Exit(Y);
    Result := Y+5-Round(10*((FKeys.ValueAt(Field,Frame)-LowV)/(HighV-LowV)));
  end;

  procedure Diamond(Frame,Radius: Integer; Fill,Border: TColor);
  var
    CX: Integer;
  begin
    CX := Center(Frame);
    C.Pen.Color := Border;
    C.Brush.Color := Fill;
    C.Polygon([Point(CX-Radius,Y),Point(CX,Y-Radius),
      Point(CX+Radius,Y),Point(CX,Y+Radius)]);
  end;

begin
  C := Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := $302922;
  C.FillRect(ClientRect);
  if (Width<=NameWidth) or (Height<6) then Exit;
  Last := Min(FDuration-1,FFirst+(Width-NameWidth-1) div FCell);
  C.Font.Size := 8;
  for Field := 0 to 5 do
  begin
    Y := ((2*Field+1)*Height) div 12;
    BottomY := ((Field+1)*Height) div 6;
    if FReadOnly then Color := $ADA297 else Color := Ink[Field];
    if Field=FField then C.Brush.Color := $594838 else C.Brush.Color := $403831;
    C.FillRect(Rect(0,Field*Height div 6,NameWidth-1,BottomY-1));
    C.Font.Color := Color;
    C.TextOut(8,Y-C.TextHeight('X') div 2,LaneNames[Field]);
    if (FKeys.Count(Field)>0) and (FFrame>=0) and (FFrame<FDuration) then
    begin
      S := FloatToStrF(FKeys.ValueAt(Field,FFrame),ffGeneral,5,0);
      C.Font.Color := clWhite;
      C.TextRect(Rect(75,Field*Height div 6,NameWidth-4,BottomY-1),
        Max(75,NameWidth-9-C.TextWidth(S)),Y-C.TextHeight('X') div 2,S);
    end;
    if Last<FFirst then Continue;
    for F := FFirst to Last do
    begin
      X := NameWidth+(F-FFirst)*FCell;
      if F=FFrame then C.Brush.Color := $624936
      else if (F+1) mod 5=0 then C.Brush.Color := $403831
      else C.Brush.Color := $38312B;
      C.FillRect(Rect(X,Field*Height div 6,X+FCell-1,BottomY-1));
    end;
    if FKeys.Count(Field)=0 then Continue;
    // Linear interpolation changes slope only at a key. Draw just the
    // visible interval and its endpoints even on million-frame timelines.
    FirstKey := FKeys.FirstIndex(Field,FFirst);
    AfterKey := FKeys.FirstIndex(Field,Last+1);
    LowV := FKeys.ValueAt(Field,FFirst);
    HighV := LowV;
    V := FKeys.ValueAt(Field,Last);
    LowV := Min(LowV,V);
    HighV := Max(HighV,V);
    for I := FirstKey to AfterKey-1 do
    begin
      V := FKeys.ValueAt(Field,FKeys.KeyFrame(Field,I));
      LowV := Min(LowV,V);
      HighV := Max(HighV,V);
    end;
    C.Pen.Color := $82705F;
    C.MoveTo(Center(FFirst),GraphY(FFirst));
    for I := FirstKey to AfterKey-1 do
    begin
      F := FKeys.KeyFrame(Field,I);
      C.LineTo(Center(F),GraphY(F));
    end;
    C.LineTo(Center(Last),GraphY(Last));
    for I := FirstKey to AfterKey-1 do
    begin
      F := FKeys.KeyFrame(Field,I);
      if F=FFrame then Diamond(F,5,Color,clWhite)
      else Diamond(F,4,Color,$231D17);
    end;
    if FKeyDrag and (Field=FField) and (FDrop>=0) and (FDrop<>FOrigin) then
      if CanDrop(FDrop) then Diamond(FDrop,6,$83C765,clWhite)
      else Diamond(FDrop,6,$5646F4,clWhite);
  end;
  if (FFrame>=FFirst) and (FFrame<=Last) then
  begin
    X := NameWidth+(FFrame-FFirst)*FCell;
    C.Brush.Color := $5646F4;
    C.FillRect(Rect(X,0,X+2,Height));
  end;
end;

end.
