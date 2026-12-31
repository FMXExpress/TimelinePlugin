unit MotionCore;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections;

const
  MaxMotionFrames = 1000000;

type
  TMotionRange = record
    First, Last: Integer;
    procedure Reset(Duration: Integer);
    procedure Clamp(Duration: Integer);
    function FrameAt(Start: Integer; ElapsedMS: Int64; FPS: Integer): Integer;
  end;

  TMotionEase = (meHold, meLinear, meIn, meOut, meInOut, meCustom);

  TMotionCurve = record
    X1, Y1, X2, Y2: Single;
    class function Standard: TMotionCurve; static;
    function IsValid: Boolean;
    function Evaluate(Time: Double): Double;
  end;

  TMotionPose = record
    X, Y, Angle, ScaleX, ScaleY, Opacity: Single;
    Visible: Boolean;
    class function AtXY(AX, AY: Single): TMotionPose; static;
  end;

  TMotionKey = record
    Frame: Integer;
    Pose: TMotionPose;
    Curve: TMotionCurve;
    Curved: Boolean;
    BendX, BendY: Single; // offset from straight midpoint in parent units
    Ease: TMotionEase; // outgoing span, ending immediately before the next key
  end;

  TMotionChannel = class(TPersistent)
  private
    FKeys: TList<TMotionKey>;
    function GetKey(Index: Integer): TMotionKey;
    function GetCount: Integer;
    procedure StoreKey(K: TMotionKey; Index: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
    function Find(Frame: Integer): Integer;
    function Sample(Frame: Integer): TMotionPose;
    procedure Put(Frame: Integer; const Pose: TMotionPose; Ease: TMotionEase);
    procedure PutCustom(Frame: Integer; const Pose: TMotionPose; const Curve: TMotionCurve);
    procedure SetBend(Frame: Integer; DX, DY: Single);
    function HasKey(Frame: Integer): Boolean;
    procedure DeleteRange(First, Last: Integer);
    procedure Remove(Frame: Integer);
    procedure InsertHold(Frame: Integer);
    procedure ReadKeys(Reader: TReader);
    procedure WriteKeys(Writer: TWriter);
    property Count: Integer read GetCount;
    property Keys[Index: Integer]: TMotionKey read GetKey; default;
  end;

  TMotionChannels = TArray<TMotionChannel>;

  // Owns copies of authored keys only. Offsets include leading empty cells.
  TMotionBlock = class
  private
    FRows: TArray<TArray<TMotionKey>>;
    FWidth, FCount: Integer;
  public
    constructor Create(const Sources: TMotionChannels; First, Last: Integer);
    function CanPlace(const Dest: TMotionChannels; Start, Duration: Integer;
      MovingFrom: Integer = -1): Boolean;
    function Place(const Dest: TMotionChannels; Start, Duration: Integer;
      MovingFrom: Integer = -1): Boolean;
    function Height: Integer;
    property Width: Integer read FWidth;
    property Count: Integer read FCount;
  end;

implementation

procedure TMotionRange.Reset(Duration: Integer);
begin
  if (Duration < 1) or (Duration > MaxMotionFrames) then
    raise ERangeError.Create('Invalid timeline duration');
  First := 0;
  Last := Duration - 1;
end;

procedure TMotionRange.Clamp(Duration: Integer);
begin
  if (Duration < 1) or (Duration > MaxMotionFrames) then
    raise ERangeError.Create('Invalid timeline duration');
  if First < 0 then First := 0;
  if First >= Duration then First := Duration - 1;
  if Last < First then Last := First;
  if Last >= Duration then Last := Duration - 1;
end;

function TMotionRange.FrameAt(Start: Integer; ElapsedMS: Int64; FPS: Integer): Integer;
var
  Span, Advance: Int64;
begin
  if (First < 0) or (Last < First) or (Last >= MaxMotionFrames) then
    raise ERangeError.Create('Invalid playback range');
  if (ElapsedMS < 0) or (FPS < 1) then
    raise ERangeError.Create('Invalid playback clock');
  if (Start < First) or (Start > Last) then Start := First;
  Span := Last - First + 1;
  // Span whole seconds always advances by an integral number of loops.
  // Reduce before multiplying to keep even a long-running clock in Int64.
  Advance := ((ElapsedMS mod (Span * 1000)) * FPS) div 1000;
  Result := First + Integer((Start - First + Advance) mod Span);
end;

class function TMotionCurve.Standard: TMotionCurve;
begin
  Result.X1 := 0.25;
  Result.Y1 := 0.1;
  Result.X2 := 0.25;
  Result.Y2 := 1;
end;

function TMotionCurve.IsValid: Boolean;
begin
  Result := (X1 >= 0) and (X1 <= 1) and (X2 >= 0) and (X2 <= 1) and
    (Y1 >= 0) and (Y1 <= 1) and (Y2 >= 0) and (Y2 <= 1);
end;

function TMotionCurve.Evaluate(Time: Double): Double;
var
  Lo, Hi, U, X: Double;
  I: Integer;
  function Cubic(A, B: Double): Double;
  var
    V: Double;
  begin
    V := 1 - U;
    Result := U * (3 * V * (V * A + U * B) + U * U);
  end;
begin
  if Time <= 0 then Exit(0);
  if Time >= 1 then Exit(1);
  // Solve x(u) = time before evaluating y(u). Bisection also handles
  // horizontal time derivatives, e.g. X1 = 1 and X2 = 0 at the midpoint.
  Lo := 0;
  Hi := 1;
  for I := 1 to 28 do
  begin
    U := (Lo + Hi) * 0.5;
    X := Cubic(X1, X2);
    if X = Time then Break;
    if X < Time then Lo := U else Hi := U;
  end;
  Result := Cubic(Y1, Y2);
end;

constructor TMotionBlock.Create(const Sources: TMotionChannels; First, Last: Integer);
var
  R, I, L, N: Integer;
  K: TMotionKey;
begin
  inherited Create;
  if (First < 0) or (Last < First) or (Last >= MaxMotionFrames) then
    raise ERangeError.Create('Invalid key selection');
  FWidth := Last - First + 1;
  SetLength(FRows, Length(Sources));
  for R := 0 to High(Sources) do
  begin
    L := Sources[R].Find(First - 1) + 1;
    N := Sources[R].Find(Last) - L + 1;
    SetLength(FRows[R], N);
    Inc(FCount, N);
    for I := 0 to N - 1 do
    begin
      K := Sources[R][L + I];
      Dec(K.Frame, First);
      FRows[R][I] := K;
    end;
  end;
end;

function TMotionBlock.Height: Integer;
begin
  Result := Length(FRows);
end;

function TMotionBlock.CanPlace(const Dest: TMotionChannels; Start, Duration: Integer;
  MovingFrom: Integer): Boolean;
var
  R, F: Integer;
  K: TMotionKey;
begin
  Result := False;
  if (Count = 0) or (Length(Dest) <> Height) or (Start < 0) or
    (Duration < Width) or (Duration > MaxMotionFrames) or
    (Start > Duration - Width) or (MovingFrom < -1) or
    (MovingFrom > Duration - Width) then Exit;
  for R := 0 to High(Dest) do
  begin
    if Dest[R] = nil then Exit;
    if MovingFrom >= 0 then
    begin
      // A move is horizontal on the same channels. Refuse stale selections.
      if Dest[R].Find(MovingFrom + Width - 1) - Dest[R].Find(MovingFrom - 1)
        <> Length(FRows[R]) then Exit;
      for K in FRows[R] do
        if not Dest[R].HasKey(MovingFrom + K.Frame) then Exit;
    end;
    for K in FRows[R] do
    begin
      F := Start + K.Frame;
      if (MovingFrom >= 0) and (F >= MovingFrom) and
         (F < MovingFrom + Width) then Continue;
      if Dest[R].HasKey(F) then Exit;
    end;
  end;
  Result := True;
end;

function TMotionBlock.Place(const Dest: TMotionChannels; Start, Duration: Integer;
  MovingFrom: Integer): Boolean;
var
  R: Integer;
  K: TMotionKey;
begin
  Result := CanPlace(Dest, Start, Duration, MovingFrom);
  if not Result then Exit;
  for R := 0 to High(Dest) do
  begin
    if MovingFrom >= 0 then
      Dest[R].DeleteRange(MovingFrom, MovingFrom + Width - 1);
    for K in FRows[R] do
    begin
      if K.Ease = meCustom then Dest[R].PutCustom(Start + K.Frame, K.Pose, K.Curve)
      else Dest[R].Put(Start + K.Frame, K.Pose, K.Ease);
      if K.Curved then Dest[R].SetBend(Start + K.Frame, K.BendX, K.BendY);
    end;
  end;
end;

class function TMotionPose.AtXY(AX, AY: Single): TMotionPose;
begin
  Result.X := AX;
  Result.Y := AY;
  Result.Angle := 0;
  Result.ScaleX := 1;
  Result.ScaleY := 1;
  Result.Opacity := 1;
  Result.Visible := True;
end;

constructor TMotionChannel.Create;
begin
  inherited;
  FKeys := TList<TMotionKey>.Create;
end;

destructor TMotionChannel.Destroy;
begin
  FKeys.Free;
  inherited;
end;

procedure TMotionChannel.Assign(Source: TPersistent);
begin
  if Source = Self then Exit;
  if Source is TMotionChannel then
  begin
    FKeys.Clear;
    FKeys.AddRange(TMotionChannel(Source).FKeys.ToArray);
  end
  else inherited;
end;

function TMotionChannel.GetKey(Index: Integer): TMotionKey;
begin
  Result := FKeys[Index];
end;

function TMotionChannel.GetCount: Integer;
begin
  Result := FKeys.Count;
end;

function TMotionChannel.Find(Frame: Integer): Integer;
var
  L, H, M: Integer;
begin
  L := 0;
  H := Count;
  while L < H do
  begin
    M := L + (H - L) div 2;
    if FKeys[M].Frame <= Frame then L := M + 1 else H := M;
  end;
  Result := L - 1;
end;

function TMotionChannel.Sample(Frame: Integer): TMotionPose;
var
  I: Integer;
  A, B: TMotionKey;
  T, Weight: Double;
  function Mix(V1, V2: Single): Single;
  begin
    Result := V1 + (V2 - V1) * T;
  end;
begin
  I := Find(Frame);
  if I < 0 then
  begin
    Result := TMotionPose.AtXY(0, 0);
    Result.Visible := False;
    Exit;
  end;
  A := FKeys[I];
  Result := A.Pose;
  if (Frame = A.Frame) or (I = Count - 1) or
     (A.Ease = meHold) or not A.Pose.Visible then Exit;
  B := FKeys[I + 1];
  if not B.Pose.Visible then Exit;
  T := (Frame - A.Frame) / (B.Frame - A.Frame);
  case A.Ease of
    meIn: T := T * T;
    meOut: T := T * (2 - T);
    meInOut: T := T * T * (3 - 2 * T);
    meCustom: T := A.Curve.Evaluate(T);
  end;
  Result.X := Mix(A.Pose.X, B.Pose.X);
  Result.Y := Mix(A.Pose.Y, B.Pose.Y);
  if A.Curved then
  begin
    Weight := 4 * T * (1 - T);
    Result.X := Result.X + Weight * A.BendX;
    Result.Y := Result.Y + Weight * A.BendY;
  end;
  Result.Angle := Mix(A.Pose.Angle, B.Pose.Angle);
  Result.ScaleX := Mix(A.Pose.ScaleX, B.Pose.ScaleX);
  Result.ScaleY := Mix(A.Pose.ScaleY, B.Pose.ScaleY);
  Result.Opacity := Mix(A.Pose.Opacity, B.Pose.Opacity);
end;

procedure TMotionChannel.Put(Frame: Integer; const Pose: TMotionPose; Ease: TMotionEase);
var
  I: Integer;
  K: TMotionKey;
begin
  K := Default(TMotionKey);
  K.Frame := Frame;
  K.Pose := Pose;
  K.Ease := Ease;
  I := Find(Frame);
  if (Ease = meCustom) and (I >= 0) and (FKeys[I].Ease = meCustom) then
    K.Curve := FKeys[I].Curve
  else K.Curve := TMotionCurve.Standard;
  StoreKey(K, I);
end;

procedure TMotionChannel.PutCustom(Frame: Integer; const Pose: TMotionPose;
  const Curve: TMotionCurve);
var
  K: TMotionKey;
begin
  if not Curve.IsValid then raise ERangeError.Create('Curve coordinates must be in 0..1');
  K := Default(TMotionKey);
  K.Frame := Frame;
  K.Pose := Pose;
  K.Ease := meCustom;
  K.Curve := Curve;
  StoreKey(K, Find(Frame));
end;

procedure TMotionChannel.StoreKey(K: TMotionKey; Index: Integer);
begin
  if (K.Frame < 0) or (K.Frame >= MaxMotionFrames) then
    raise ERangeError.Create('Frame outside timeline');
  if (Index >= 0) and (FKeys[Index].Frame = K.Frame) then
  begin
    K.Curved := FKeys[Index].Curved;
    K.BendX := FKeys[Index].BendX;
    K.BendY := FKeys[Index].BendY;
    FKeys[Index] := K;
  end
  else FKeys.Insert(Index + 1, K);
end;

procedure TMotionChannel.SetBend(Frame: Integer; DX, DY: Single);
var
  I: Integer;
  K: TMotionKey;
begin
  I := Find(Frame);
  if (I < 0) or (FKeys[I].Frame <> Frame) then
    raise ERangeError.Create('A motion path must start at a key');
  K := FKeys[I];
  K.BendX := DX;
  K.BendY := DY;
  K.Curved := (DX <> 0) or (DY <> 0);
  FKeys[I] := K;
end;

function TMotionChannel.HasKey(Frame: Integer): Boolean;
var
  I: Integer;
begin
  I := Find(Frame);
  Result := (I >= 0) and (FKeys[I].Frame = Frame);
end;

procedure TMotionChannel.DeleteRange(First, Last: Integer);
var
  L, N: Integer;
begin
  if (First < 0) or (Last < First) then Exit;
  L := Find(First - 1) + 1;
  N := Find(Last) - L + 1;
  if N > 0 then FKeys.DeleteRange(L, N);
end;

procedure TMotionChannel.Remove(Frame: Integer);
var
  I: Integer;
begin
  I := Find(Frame);
  if (I >= 0) and (FKeys[I].Frame = Frame) then FKeys.Delete(I);
end;

procedure TMotionChannel.InsertHold(Frame: Integer);
var
  I: Integer;
  K: TMotionKey;
begin
  if (Frame < 0) or (Frame >= MaxMotionFrames - 1) or
    ((Count > 0) and (FKeys.Last.Frame >= MaxMotionFrames - 1)) then
    raise ERangeError.Create('Cannot extend track');
  // Extending inside a tween stretches it by one tick.
  for I := Count - 1 downto Find(Frame) + 1 do
  begin
    K := FKeys[I];
    Inc(K.Frame);
    FKeys[I] := K;
  end;
end;

procedure TMotionChannel.WriteKeys(Writer: TWriter);
var
  K: TMotionKey;
  Version: Integer;
begin
  Version := 1;
  for K in FKeys do
  begin
    if K.Curved then
    begin
      Version := 3;
      Break;
    end;
    if K.Ease = meCustom then Version := 2;
  end;
  Writer.WriteListBegin;
  Writer.WriteInteger(Version);
  for K in FKeys do
  begin
    Writer.WriteInteger(K.Frame);
    Writer.WriteInteger(Ord(K.Ease));
    Writer.WriteBoolean(K.Pose.Visible);
    Writer.WriteFloat(K.Pose.X);
    Writer.WriteFloat(K.Pose.Y);
    Writer.WriteFloat(K.Pose.Angle);
    Writer.WriteFloat(K.Pose.ScaleX);
    Writer.WriteFloat(K.Pose.ScaleY);
    Writer.WriteFloat(K.Pose.Opacity);
    if K.Ease = meCustom then
    begin
      Writer.WriteFloat(K.Curve.X1);
      Writer.WriteFloat(K.Curve.Y1);
      Writer.WriteFloat(K.Curve.X2);
      Writer.WriteFloat(K.Curve.Y2);
    end;
    if Version = 3 then
    begin
      Writer.WriteBoolean(K.Curved);
      if K.Curved then
      begin
        Writer.WriteFloat(K.BendX);
        Writer.WriteFloat(K.BendY);
      end;
    end;
  end;
  Writer.WriteListEnd;
end;

procedure TMotionChannel.ReadKeys(Reader: TReader);
var
  F, E, Version: Integer;
  DX, DY: Single;
  Curve: TMotionCurve;
  P: TMotionPose;
begin
  Reader.ReadListBegin;
  Version := Reader.ReadInteger;
  if (Version < 1) or (Version > 3) then raise EReadError.Create('Unknown motion version');
  FKeys.Clear;
  while not Reader.EndOfList do
  begin
    F := Reader.ReadInteger;
    E := Reader.ReadInteger;
    if (E < 0) or (E > Ord(High(TMotionEase))) or
       ((Version = 1) and (E = Ord(meCustom))) then
      raise EReadError.Create('Invalid easing');
    P.Visible := Reader.ReadBoolean;
    P.X := Reader.ReadFloat;
    P.Y := Reader.ReadFloat;
    P.Angle := Reader.ReadFloat;
    P.ScaleX := Reader.ReadFloat;
    P.ScaleY := Reader.ReadFloat;
    P.Opacity := Reader.ReadFloat;
    if E = Ord(meCustom) then
    begin
      Curve.X1 := Reader.ReadFloat;
      Curve.Y1 := Reader.ReadFloat;
      Curve.X2 := Reader.ReadFloat;
      Curve.Y2 := Reader.ReadFloat;
      if not Curve.IsValid then raise EReadError.Create('Invalid curve');
      PutCustom(F, P, Curve);
    end
    else Put(F, P, TMotionEase(E));
    if Version = 3 then
      if Reader.ReadBoolean then
      begin
        DX := Reader.ReadFloat;
        DY := Reader.ReadFloat;
        SetBend(F, DX, DY);
      end;
  end;
  Reader.ReadListEnd;
end;

end.
