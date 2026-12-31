unit MotionClips;

interface

uses
  System.SysUtils, MotionCore;

type
  EMotionClipError = class(Exception);

procedure SaveMotionClip(const FileName: string; Channel: TMotionChannel; First, Last: Integer);
function LoadMotionClip(const FileName: string; Channel: TMotionChannel): Integer;

implementation

uses
  System.Classes;

const
  ClipMagic = $314C434D; // MCL1
  MaxClipKeys = 100000;

// Fixed little-endian layout on Delphi targets. Only 32-bit integers, bytes
// and IEEE-754 binary32 values. No component references, names or actions.
type
  TClipHeader = packed record
    Magic: Cardinal;
    Duration, KeyCount: Integer;
  end;

  TClipKey = packed record
    Frame: Integer;
    Ease, Visible, Curved, Reserved: Byte;
    X, Y, Angle, ScaleX, ScaleY, Opacity: Single;
    X1, Y1, X2, Y2, BendX, BendY: Single;
  end;

procedure Require(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise EMotionClipError.Create(Msg);
end;

function InBounds(const Value: Single; LowLimit, HighLimit: Single): Boolean;
var
  Bits: Cardinal;
begin
  Move(Value, Bits, SizeOf(Bits));
  if (Bits and $7F800000) = $7F800000 then Exit(False);
  Result := (Value >= LowLimit) and (Value <= HighLimit);
end;

procedure ValidateKey(const K: TClipKey; Previous, Duration: Integer);
begin
  Require((K.Frame > Previous) and (K.Frame < Duration), 'Invalid clip frame order');
  Require((K.Ease <= Byte(High(TMotionEase))) and (K.Visible <= 1) and
    (K.Curved <= 1) and (K.Reserved = 0), 'Invalid clip flags');
  Require(InBounds(K.X, -1000000, 1000000) and InBounds(K.Y, -1000000, 1000000)
    and InBounds(K.Angle, -1000000, 1000000) and InBounds(K.ScaleX, -1000, 1000)
    and InBounds(K.ScaleY, -1000, 1000) and InBounds(K.Opacity, 0, 1),
    'Clip pose outside supported range');
  Require(InBounds(K.X1, 0, 1) and InBounds(K.Y1, 0, 1) and
    InBounds(K.X2, 0, 1) and InBounds(K.Y2, 0, 1), 'Invalid clip curve');
  Require(InBounds(K.BendX, -1000000, 1000000) and InBounds(K.BendY, -1000000, 1000000),
    'Invalid clip bend');
  Require((K.Curved = 1) = ((K.BendX <> 0) or (K.BendY <> 0)), 'Inconsistent clip bend');
end;

procedure SaveMotionClip(const FileName: string; Channel: TMotionChannel; First, Last: Integer);
var
  Header: TClipHeader;
  K: TClipKey;
  Key: TMotionKey;
  I, StartIndex: Integer;
  Data: TMemoryStream;
begin
  Require(Assigned(Channel), 'Missing source track');
  Require((First >= 0) and (Last >= First) and (Last < MaxMotionFrames), 'Invalid clip range');
  StartIndex := Channel.Find(First - 1) + 1;
  Header.Magic := ClipMagic;
  Header.Duration := Last - First + 1;
  Header.KeyCount := Channel.Find(Last) - StartIndex + 1;
  Require(Header.KeyCount > 0, 'Select at least one key to save');
  Require(Header.KeyCount <= MaxClipKeys, 'Clip exceeds 100000 keys');
  Data := TMemoryStream.Create;
  try
    Data.WriteBuffer(Header, SizeOf(Header));
    for I := StartIndex to StartIndex + Header.KeyCount - 1 do
    begin
      Key := Channel[I];
      K.Frame := Key.Frame - First;
      K.Ease := Ord(Key.Ease);
      K.Visible := Ord(Key.Pose.Visible);
      K.Curved := Ord(Key.Curved);
      K.Reserved := 0;
      K.X := Key.Pose.X;
      K.Y := Key.Pose.Y;
      K.Angle := Key.Pose.Angle;
      K.ScaleX := Key.Pose.ScaleX;
      K.ScaleY := Key.Pose.ScaleY;
      K.Opacity := Key.Pose.Opacity;
      K.X1 := Key.Curve.X1;
      K.Y1 := Key.Curve.Y1;
      K.X2 := Key.Curve.X2;
      K.Y2 := Key.Curve.Y2;
      K.BendX := Key.BendX;
      K.BendY := Key.BendY;
      ValidateKey(K, -1, Header.Duration);
      Data.WriteBuffer(K, SizeOf(K));
    end;
    Data.SaveToFile(FileName);
  finally
    Data.Free;
  end;
end;

function LoadMotionClip(const FileName: string; Channel: TMotionChannel): Integer;
var
  Source: TFileStream;
  Data: TMemoryStream;
  Header: TClipHeader;
  K: TClipKey;
  Pose: TMotionPose;
  Curve: TMotionCurve;
  Pending: TMotionChannel;
  I, Previous: Integer;
begin
  Require(Assigned(Channel), 'Missing destination track');
  Require(Channel.Count = 0, 'Load clips into an empty track');
  Data := TMemoryStream.Create;
  try
    Source := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
    try
      Require(Source.Size >= SizeOf(Header), 'Incomplete clip header');
      Source.ReadBuffer(Header, SizeOf(Header));
      Require(Header.Magic = ClipMagic, 'Unknown clip format');
      Require((Header.Duration >= 1) and (Header.Duration <= MaxMotionFrames) and
        (Header.KeyCount >= 1) and (Header.KeyCount <= MaxClipKeys) and
        (Header.KeyCount <= Header.Duration), 'Invalid clip size');
      Require(Source.Size = SizeOf(Header) + Header.KeyCount * SizeOf(K), 'Invalid clip length');
      Data.CopyFrom(Source, Header.KeyCount * SizeOf(K));
    finally
      Source.Free;
    end;
    Data.Position := 0;
    Pending := TMotionChannel.Create;
    try
      Previous := -1;
      for I := 1 to Header.KeyCount do
      begin
        Data.ReadBuffer(K, SizeOf(K));
        ValidateKey(K, Previous, Header.Duration);
        Previous := K.Frame;
        Pose.X := K.X;
        Pose.Y := K.Y;
        Pose.Angle := K.Angle;
        Pose.ScaleX := K.ScaleX;
        Pose.ScaleY := K.ScaleY;
        Pose.Opacity := K.Opacity;
        Pose.Visible := K.Visible = 1;
        if K.Ease = Byte(meCustom) then
        begin
          Curve.X1 := K.X1;
          Curve.Y1 := K.Y1;
          Curve.X2 := K.X2;
          Curve.Y2 := K.Y2;
          Pending.PutCustom(K.Frame, Pose, Curve);
        end
        else Pending.Put(K.Frame, Pose, TMotionEase(K.Ease));
        if K.Curved = 1 then Pending.SetBend(K.Frame, K.BendX, K.BendY);
      end;
      Channel.Assign(Pending);
      Result := Header.Duration;
    finally
      Pending.Free;
    end;
  finally
    Data.Free;
  end;
end;

end.
