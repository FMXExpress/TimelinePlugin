unit MotionShapes;

interface

uses
  System.SysUtils, System.Types;

// Each endpoint is one closed contour in local coordinates, for example
// '0,0 100,0 100,80 0,80'. Separate x,y pairs with whitespace. Use a dot
// for fractions and no thousands separators. The closing edge is implicit.
// Use 3..512 vertices in matching order. Equal endpoints give a fixed mask.
// Vertex i moves linearly to vertex i. Repeated points allow a collapsed edge.
// First and Last are zero-based, inclusive, with 0 <= First < Last.
// Samples before First or after Last hold the respective endpoint.
type
  EMotionShapeError = class(EArgumentException);

  // Compile once for repeated playback/export samples.
  TMotionPolygonTween = record
  private
    FFrom, FTo: TArray<TPointF>;
    FFirst, FLast: Integer;
  public
    class function Parse(const A,B: string; First,Last: Integer): TMotionPolygonTween; static;
    function Points(Frame: Integer): TArray<TPointF>;
    function Path(Frame: Integer): string;
  end;

procedure ValidateMotionShape(const A,B: string; First,Last: Integer);
function MotionPolygonPoints(const A,B: string; First,Last,Frame: Integer): TArray<TPointF>;
function MotionPolygon(const A,B: string; First,Last,Frame: Integer): string;

implementation

const
  MaxPoints = 512;
  MaxCoordinate = 1000000;
  White = [#9,#10,#13,' '];

function ParseContour(const S: string): TArray<TPointF>;
var
  I, N, Count: Integer;
  Format: TFormatSettings;
  function Coordinate: Single;
  var
    Start, Digits: Integer;
    V: Double;
  begin
    Start := I;
    if (I <= N) and CharInSet(S[I],['-','+']) then Inc(I);
    Digits := I;
    while (I <= N) and CharInSet(S[I],['0'..'9']) do Inc(I);
    Digits := I-Digits;
    if (I <= N) and (S[I] = '.') then
    begin
      Inc(I);
      while (I <= N) and CharInSet(S[I],['0'..'9']) do
      begin
        Inc(I);
        Inc(Digits);
      end;
    end;
    if (Digits = 0) or (I-Start > 24) or
       not TryStrToFloat(Copy(S,Start,I-Start),V,Format) or (Abs(V)>MaxCoordinate) then
      raise EMotionShapeError.CreateFmt('Invalid coordinate at character %d', [Start]);
    Result := V;
  end;
begin
  N := Length(S);
  if N > 32768 then raise EMotionShapeError.Create('Polygon text exceeds 32768 characters');
  Format := TFormatSettings.Invariant;
  Result := nil;
  I := 1;
  Count := 0;
  while I <= N do
  begin
    while (I <= N) and CharInSet(S[I],White) do Inc(I);
    if I > N then Break;
    if Count >= MaxPoints then raise EMotionShapeError.Create('Maximum 512 polygon vertices');
    if Count = Length(Result) then SetLength(Result,Count*2+4);
    Result[Count].X := Coordinate;
    if (I > N) or (S[I] <> ',') then
      raise EMotionShapeError.CreateFmt('Expected x,y at vertex %d',[Count+1]);
    Inc(I);
    Result[Count].Y := Coordinate;
    if (I <= N) and not CharInSet(S[I],White) then
      raise EMotionShapeError.CreateFmt('Expected a space after vertex %d',[Count+1]);
    Inc(Count);
  end;
  if Count < 3 then raise EMotionShapeError.Create('A polygon needs at least three vertices');
  SetLength(Result,Count);
end;

class function TMotionPolygonTween.Parse(const A,B: string; First,Last: Integer): TMotionPolygonTween;
begin
  if (First < 0) or (Last <= First) then
    raise EMotionShapeError.Create('End frame must follow a nonnegative start frame');
  Result.FFirst := First;
  Result.FLast := Last;
  Result.FFrom := ParseContour(A);
  if A = B then Result.FTo := Result.FFrom else Result.FTo := ParseContour(B);
  if Length(Result.FFrom) <> Length(Result.FTo) then
    raise EMotionShapeError.Create('Both polygons need the same number of vertices');
end;

function TMotionPolygonTween.Points(Frame: Integer): TArray<TPointF>;
var
  I: Integer;
  T: Double;
begin
  if Length(FFrom)=0 then raise EMotionShapeError.Create('Missing polygon');
  if Frame <= FFirst then Exit(Copy(FFrom));
  if Frame >= FLast then Exit(Copy(FTo));
  T := (Frame-FFirst)/(FLast-FFirst);
  Result := nil;
  SetLength(Result,Length(FFrom));
  for I := 0 to High(Result) do
  begin
    Result[I].X := FFrom[I].X*(1-T) + FTo[I].X*T;
    Result[I].Y := FFrom[I].Y*(1-T) + FTo[I].Y*T;
  end;
end;

function TMotionPolygonTween.Path(Frame: Integer): string;
var
  P: TArray<TPointF>;
  Buf: TStringBuilder;
  I: Integer;
  Format: TFormatSettings;
begin
  P := Points(Frame);
  Format := TFormatSettings.Invariant;
  Buf := TStringBuilder.Create(Length(P)*24);
  try
    for I := 0 to High(P) do
    begin
      if I = 0 then Buf.Append('M ') else Buf.Append(' L ');
      Buf.Append(FormatFloat('0.######',P[I].X,Format));
      Buf.Append(' ');
      Buf.Append(FormatFloat('0.######',P[I].Y,Format));
    end;
    Buf.Append(' Z');
    Result := Buf.ToString;
  finally
    Buf.Free;
  end;
end;

procedure ValidateMotionShape(const A,B: string; First,Last: Integer);
begin
  TMotionPolygonTween.Parse(A,B,First,Last);
end;

function MotionPolygonPoints(const A,B: string; First,Last,Frame: Integer): TArray<TPointF>;
begin
  Result := TMotionPolygonTween.Parse(A,B,First,Last).Points(Frame);
end;

function MotionPolygon(const A,B: string; First,Last,Frame: Integer): string;
begin
  Result := TMotionPolygonTween.Parse(A,B,First,Last).Path(Frame);
end;

end.
