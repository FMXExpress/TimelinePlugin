unit MotionCore;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections;

const
  MaxMotionFrames = 1000000;

type
  TMotionEase = (meHold, meLinear, meIn, meOut, meInOut);

  TMotionPose = record
    X, Y, Angle, ScaleX, ScaleY, Opacity: Single;
    Visible: Boolean;
    class function AtXY(AX, AY: Single): TMotionPose; static;
  end;

  TMotionKey = record
    Frame: Integer;
    Pose: TMotionPose;
    Ease: TMotionEase; // outgoing span, ending immediately before the next key
  end;

  TMotionChannel = class(TPersistent)
  private
    FKeys: TList<TMotionKey>;
    function GetKey(Index: Integer): TMotionKey;
    function GetCount: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
    function Find(Frame: Integer): Integer;
    function Sample(Frame: Integer): TMotionPose;
    procedure Put(Frame: Integer; const Pose: TMotionPose; Ease: TMotionEase);
    procedure Remove(Frame: Integer);
    procedure InsertHold(Frame: Integer);
    procedure ReadKeys(Reader: TReader);
    procedure WriteKeys(Writer: TWriter);
    property Count: Integer read GetCount;
    property Keys[Index: Integer]: TMotionKey read GetKey; default;
  end;

implementation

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
  T: Double;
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
  end;
  Result.X := Mix(A.Pose.X, B.Pose.X);
  Result.Y := Mix(A.Pose.Y, B.Pose.Y);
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
  if (Frame < 0) or (Frame >= MaxMotionFrames) then
    raise ERangeError.Create('Frame outside timeline');
  K.Frame := Frame;
  K.Pose := Pose;
  K.Ease := Ease;
  I := Find(Frame);
  if (I >= 0) and (FKeys[I].Frame = Frame) then FKeys[I] := K
  else FKeys.Insert(I + 1, K);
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
begin
  Writer.WriteListBegin;
  Writer.WriteInteger(1);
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
  end;
  Writer.WriteListEnd;
end;

procedure TMotionChannel.ReadKeys(Reader: TReader);
var
  F, E: Integer;
  P: TMotionPose;
begin
  Reader.ReadListBegin;
  if Reader.ReadInteger <> 1 then raise EReadError.Create('Unknown motion version');
  FKeys.Clear;
  while not Reader.EndOfList do
  begin
    F := Reader.ReadInteger;
    E := Reader.ReadInteger;
    if (E < 0) or (E > Ord(High(TMotionEase))) then
      raise EReadError.Create('Invalid easing');
    P.Visible := Reader.ReadBoolean;
    P.X := Reader.ReadFloat;
    P.Y := Reader.ReadFloat;
    P.Angle := Reader.ReadFloat;
    P.ScaleX := Reader.ReadFloat;
    P.ScaleY := Reader.ReadFloat;
    P.Opacity := Reader.ReadFloat;
    Put(F, P, TMotionEase(E));
  end;
  Reader.ReadListEnd;
end;

end.
