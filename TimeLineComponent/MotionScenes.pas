unit MotionScenes;

interface

uses System.Classes, System.SysUtils;

type
  TMotionScene = record
    Title: string;
    First, Last, LabelIndex: Integer;
  end;

function MotionSceneList(Labels: TStrings; Duration: Integer): TArray<TMotionScene>;
function TryMotionScene(Labels: TStrings; Duration: Integer; const Name: string;
  out First, Last: Integer): Boolean;
// Index is the original FrameLabels index. Use -1 to add a scene.
function StoreMotionScene(Labels: TStrings; Duration, Index: Integer;
  const Name: string; Start: Integer): Integer;

implementation

uses System.Generics.Collections, System.Generics.Defaults;

const
  Prefix = 'scene:';

function ParseMarker(const Entry: string; out Title: string; out Start: Integer): Boolean;
var
  I: Integer;
  Key: string;
begin
  Title := '';
  Start := -1;
  I := Pos('=',Entry);
  if I=0 then Exit(False);
  Key := Trim(Copy(Entry,1,I-1));
  if not SameText(Copy(Key,1,Length(Prefix)),Prefix) then Exit(False);
  Title := Trim(Copy(Key,Length(Prefix)+1,MaxInt));
  Result := (Title<>'') and TryStrToInt(Trim(Copy(Entry,I+1,MaxInt)),Start);
end;

function MotionSceneList(Labels: TStrings; Duration: Integer): TArray<TMotionScene>;
var
  I,N,F,Next: Integer;
  Title: string;
begin
  Result := nil;
  if (Labels=nil) or (Duration<=0) then Exit;
  SetLength(Result,Labels.Count);
  N := 0;
  for I := 0 to Labels.Count-1 do
    if ParseMarker(Labels[I],Title,F) and (F>=0) and (F<Duration) then
    begin
      Result[N].Title := Title;
      Result[N].First := F;
      Result[N].LabelIndex := I;
      Inc(N);
    end;
  SetLength(Result,N);
  if N=0 then Exit;
  TArray.Sort<TMotionScene>(Result,TComparer<TMotionScene>.Construct(
    function(const A,B: TMotionScene): Integer
    begin
      Result := A.First-B.First;
      if Result=0 then Result := A.LabelIndex-B.LabelIndex;
    end));
  Next := Duration;
  for I := N-1 downto 0 do
  begin
    if (I<N-1) and (Result[I+1].First<>Result[I].First) then
      Next := Result[I+1].First;
    Result[I].Last := Next-1;
  end;
end;

function TryMotionScene(Labels: TStrings; Duration: Integer; const Name: string;
  out First, Last: Integer): Boolean;
var
  I,F,Candidate,Limit: Integer;
  Key,Title: string;
begin
  First := -1;
  Last := -1;
  Result := False;
  Key := Trim(Name);
  if (Labels=nil) or (Duration<=0) or (Key='') then Exit;
  Candidate := -1;
  for I := 0 to Labels.Count-1 do
  begin
    if not ParseMarker(Labels[I],Title,F) then
    begin
      if SameText(Title,Key) then Exit;
      Continue;
    end;
    if not SameText(Title,Key) then Continue;
    if (Candidate>=0) or (F<0) or (F>=Duration) then Exit;
    Candidate := F;
  end;
  if Candidate<0 then Exit;
  Limit := Duration;
  for I := 0 to Labels.Count-1 do
    if ParseMarker(Labels[I],Title,F) then
    begin
      if (F=Candidate) and not SameText(Title,Key) then Exit;
      if (F>Candidate) and (F<Limit) then Limit := F;
    end;
  First := Candidate;
  Last := Limit-1;
  Result := True;
end;

function StoreMotionScene(Labels: TStrings; Duration, Index: Integer;
  const Name: string; Start: Integer): Integer;
var
  I,F: Integer;
  Title,Key,Entry: string;
  Valid: Boolean;
begin
  if Labels=nil then raise EArgumentNilException.Create('Labels');
  if (Start<0) or (Start>=Duration) then
    raise ERangeError.Create('Choose a start frame inside the timeline.');
  if (Index< -1) or (Index>=Labels.Count) then
    raise ERangeError.Create('Unknown scene index.');
  if (Index>=0) and not ParseMarker(Labels[Index],Title,F) then
    raise EArgumentException.Create('Only a scene marker can be replaced.');
  Key := Trim(Name);
  if (Key='') or (Pos('=',Key)>0) or (Pos(#13,Key)>0) or (Pos(#10,Key)>0) then
    raise EArgumentException.Create('Enter a scene name without line breaks or equals signs.');
  for I := 0 to Labels.Count-1 do
    if I<>Index then
    begin
      Valid := ParseMarker(Labels[I],Title,F);
      if SameText(Title,Key) then
        raise EArgumentException.Create('This scene name is already in use.');
      if Valid and (F=Start) then
        raise EArgumentException.Create('A scene already begins at this frame.');
    end;
  Entry := Prefix+Key+'='+IntToStr(Start);
  if Index<0 then Result := Labels.Add(Entry)
  else
  begin
    Labels[Index] := Entry;
    Result := Index;
  end;
end;

end.
