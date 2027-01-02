unit MotionProperties;

interface

uses System.Generics.Collections, MotionCore;

type
  // Separate sparse clocks for X, Y, scale X, scale Y, angle and opacity.
  // The pose channel still owns visibility and any properties without keys.
  TMotionProperties = class
  private type
    TScalarKey = record
      Frame: Integer;
      Value: Single;
    end;
    TKeys = TList<TScalarKey>;
  private
    FKeys: array[0..5] of TKeys;
    class procedure CheckField(Field: Integer); static;
    class function LowerBound(Keys: TKeys; Frame: Integer): Integer; static;
    class function Sample(Keys: TKeys; Frame: Integer): Single; static;
  public
    constructor Create(const Data: string);
    destructor Destroy; override;
    procedure Apply(Frame: Integer; var Pose: TMotionPose);
    procedure Put(Field, Frame: Integer; Value: Single);
    procedure Remove(Field, Frame: Integer);
    // False leaves the field untouched, including drops onto the source.
    function MoveKey(Field, FromFrame, ToFrame: Integer; Duplicate: Boolean): Boolean;
    function ValueAt(Field, Frame: Integer): Single;
    // First key at or after Frame, or Count(Field) if none follows.
    function FirstIndex(Field, Frame: Integer): Integer;
    function Encode: string;
    function HasKey(Field, Frame: Integer): Boolean;
    function Count(Field: Integer): Integer;
    function KeyFrame(Field, Index: Integer): Integer;
  end;

implementation

uses System.SysUtils, System.Math;

constructor TMotionProperties.Create(const Data: string);
var
  First, I, Field, Frame: Integer;
  Parts: TArray<string>;
  V: Single;
  Format: TFormatSettings;
begin
  inherited Create;
  if Data = '' then Exit;
  Format := TFormatSettings.Invariant;
  First := 1;
  // Decode one field:frame:value entry at a time. Entries within each
  // property are strictly increasing so loading never shifts earlier keys.
  for I := 1 to Length(Data)+1 do
  begin
    if I-First > 64 then raise EConvertError.Create('Property key is too long');
    if (I <= Length(Data)) and (Data[I] <> ';') then Continue;
    Parts := Copy(Data,First,I-First).Split([':']);
    if (Length(Parts) <> 3) or not TryStrToInt(Parts[0],Field) or
      not TryStrToInt(Parts[1],Frame) or not TryStrToFloat(Parts[2],V,Format) then
      raise EConvertError.Create('Invalid motion property key');
    CheckField(Field);
    if Assigned(FKeys[Field]) and (Frame <= FKeys[Field].Last.Frame) then
      raise EConvertError.Create('Duplicate or unordered motion property key');
    Put(Field,Frame,V);
    First := I+1;
  end;
end;

destructor TMotionProperties.Destroy;
var
  I: Integer;
begin
  for I := Low(FKeys) to High(FKeys) do FKeys[I].Free;
  inherited;
end;

class procedure TMotionProperties.CheckField(Field: Integer);
begin
  if (Field < 0) or (Field > 5) then
    raise ERangeError.Create('Invalid motion property');
end;

class function TMotionProperties.LowerBound(Keys: TKeys; Frame: Integer): Integer;
var
  Last, Mid: Integer;
begin
  Result := 0;
  Last := Keys.Count;
  while Result < Last do
  begin
    Mid := (Result+Last) div 2;
    if Keys[Mid].Frame < Frame then Result := Mid+1
    else Last := Mid;
  end;
end;

procedure TMotionProperties.Put(Field, Frame: Integer; Value: Single);
var
  I: Integer;
  Keys: TKeys;
  K: TScalarKey;
begin
  CheckField(Field);
  if (Frame < 0) or (Frame >= MaxMotionFrames) then
    raise ERangeError.Create('Property key outside timeline');
  if IsNan(Value) or IsInfinite(Value) then
    raise ERangeError.Create('Expected a finite motion property value');
  if (Field = 5) and ((Value < 0) or (Value > 1)) then
    raise ERangeError.Create('Opacity must be between 0 and 1');
  if FKeys[Field] = nil then FKeys[Field] := TKeys.Create;
  Keys := FKeys[Field];
  K.Frame := Frame;
  K.Value := Value;
  if (Keys.Count = 0) or (Frame > Keys.Last.Frame) then
  begin
    Keys.Add(K);
    Exit;
  end;
  I := LowerBound(Keys,Frame);
  if Keys[I].Frame = Frame then Keys[I] := K
  else Keys.Insert(I,K);
end;

procedure TMotionProperties.Remove(Field, Frame: Integer);
var
  I: Integer;
  Keys: TKeys;
begin
  CheckField(Field);
  Keys := FKeys[Field];
  if Keys = nil then Exit;
  I := LowerBound(Keys,Frame);
  if (I < Keys.Count) and (Keys[I].Frame = Frame) then Keys.Delete(I);
  if Keys.Count = 0 then FreeAndNil(FKeys[Field]);
end;

function TMotionProperties.MoveKey(Field, FromFrame, ToFrame: Integer;
  Duplicate: Boolean): Boolean;
var
  Keys: TKeys;
  Src, Dest: Integer;
  K: TScalarKey;
begin
  CheckField(Field);
  Result := False;
  Keys := FKeys[Field];
  if (Keys = nil) or (FromFrame = ToFrame) or (ToFrame < 0) or
     (ToFrame >= MaxMotionFrames) then Exit;
  Src := LowerBound(Keys,FromFrame);
  if (Src = Keys.Count) or (Keys[Src].Frame <> FromFrame) then Exit;
  Dest := LowerBound(Keys,ToFrame);
  if (Dest < Keys.Count) and (Keys[Dest].Frame = ToFrame) then Exit;
  K := Keys[Src];
  K.Frame := ToFrame;
  // Inserting first preserves the original if the list cannot grow.
  Keys.Insert(Dest,K);
  if not Duplicate then
  begin
    if Dest <= Src then Inc(Src);
    Keys.Delete(Src);
  end;
  Result := True;
end;

function TMotionProperties.ValueAt(Field, Frame: Integer): Single;
begin
  if Count(Field) = 0 then
    raise ERangeError.Create('Cannot sample an empty property channel');
  Result := Sample(FKeys[Field],Frame);
end;

function TMotionProperties.FirstIndex(Field, Frame: Integer): Integer;
begin
  CheckField(Field);
  if FKeys[Field] = nil then Exit(0);
  Result := LowerBound(FKeys[Field],Frame);
end;

function TMotionProperties.HasKey(Field, Frame: Integer): Boolean;
var
  I: Integer;
  Keys: TKeys;
begin
  CheckField(Field);
  Keys := FKeys[Field];
  if Keys = nil then Exit(False);
  I := LowerBound(Keys,Frame);
  Result := (I < Keys.Count) and (Keys[I].Frame = Frame);
end;

function TMotionProperties.Count(Field: Integer): Integer;
begin
  CheckField(Field);
  if FKeys[Field] = nil then Exit(0);
  Result := FKeys[Field].Count;
end;

function TMotionProperties.KeyFrame(Field, Index: Integer): Integer;
begin
  if (Index < 0) or (Index >= Count(Field)) then
    raise ERangeError.Create('Property key index outside channel');
  Result := FKeys[Field][Index].Frame;
end;

class function TMotionProperties.Sample(Keys: TKeys; Frame: Integer): Single;
var
  I: Integer;
  A, B: TScalarKey;
  T: Double;
begin
  I := LowerBound(Keys,Frame);
  if I = Keys.Count then Exit(Keys.Last.Value);
  B := Keys[I];
  if (I = 0) or (B.Frame = Frame) then Exit(B.Value);
  A := Keys[I-1];
  T := (Frame-A.Frame)/(B.Frame-A.Frame);
  Result := (1-T)*A.Value + T*B.Value;
end;

procedure TMotionProperties.Apply(Frame: Integer; var Pose: TMotionPose);
begin
  if Assigned(FKeys[0]) then Pose.X := Sample(FKeys[0],Frame);
  if Assigned(FKeys[1]) then Pose.Y := Sample(FKeys[1],Frame);
  if Assigned(FKeys[2]) then Pose.ScaleX := Sample(FKeys[2],Frame);
  if Assigned(FKeys[3]) then Pose.ScaleY := Sample(FKeys[3],Frame);
  if Assigned(FKeys[4]) then Pose.Angle := Sample(FKeys[4],Frame);
  if Assigned(FKeys[5]) then Pose.Opacity := Sample(FKeys[5],Frame);
end;

function TMotionProperties.Encode: string;
var
  Builder: TStringBuilder;
  Field: Integer;
  K: TScalarKey;
  Format: TFormatSettings;
begin
  Format := TFormatSettings.Invariant;
  Builder := TStringBuilder.Create;
  try
    for Field := Low(FKeys) to High(FKeys) do
      if FKeys[Field] <> nil then
        for K in FKeys[Field] do
        begin
          if Builder.Length <> 0 then Builder.Append(';');
          Builder.Append(Field).Append(':').Append(K.Frame).Append(':');
          // Nine decimal digits round-trip a binary32 value.
          Builder.Append(FloatToStrF(K.Value,ffGeneral,9,0,Format));
        end;
    Result := Builder.ToString;
  finally
    Builder.Free;
  end;
end;

end.
