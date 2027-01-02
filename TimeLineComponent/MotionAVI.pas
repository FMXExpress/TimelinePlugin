unit MotionAVI;

interface

uses System.SysUtils, MotionTimeline;

procedure ExportMotionAVI(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline; const Wave: TBytes);

implementation

uses
  System.Classes, System.IOUtils, System.Math, FMX.Graphics, FMX.Types,
  MotionAudio, MotionGIF;

type
  TAVIWriter = class
  private
    Output: TFileStream;
    Index: TMemoryStream;
    PCM, Row: TBytes;
    Rate, Align, Samples, Frames, FPS, FrameBytes, Movie: Integer;
    procedure Four(const Value: AnsiString);
    procedure D(Value: Cardinal);
    procedure W(Value: Word);
    function BeginChunk(const ID: AnsiString): Integer;
    procedure Finish(Start: Integer);
    procedure AddIndex(const ID: AnsiString; Size: Integer);
    procedure Header(Width,Height: Integer);
    procedure Frame(Number: Integer; Image: TBitmap);
  end;

procedure TAVIWriter.Four(const Value: AnsiString);
begin
  Output.WriteBuffer(Value[1],4);
end;

procedure TAVIWriter.D(Value: Cardinal);
begin
  Output.WriteBuffer(Value,4);
end;

procedure TAVIWriter.W(Value: Word);
begin
  Output.WriteBuffer(Value,2);
end;

function TAVIWriter.BeginChunk(const ID: AnsiString): Integer;
begin
  Four(ID);
  Result := Output.Position;
  D(0);
end;

procedure TAVIWriter.Finish(Start: Integer);
var
  Last: Int64;
begin
  Last := Output.Position;
  Output.Position := Start;
  D(Last-Start-4);
  Output.Position := Last;
end;

procedure TAVIWriter.AddIndex(const ID: AnsiString; Size: Integer);
var
  Entry: array[0..3] of Cardinal;
begin
  Move(ID[1],Entry[0],4);
  Entry[1] := $10;
  Entry[2] := Output.Position-Movie-4;
  Entry[3] := Size;
  Index.WriteBuffer(Entry,SizeOf(Entry));
  Four(ID);
  D(Size);
end;

procedure TAVIWriter.Header(Width,Height: Integer);
var
  Main, StreamList: Integer;
begin
  SetLength(Row,(Width*3+3) and not 3);
  FrameBytes := Length(Row)*Height;
  BeginChunk('RIFF');
  Four('AVI ');
  Main := BeginChunk('LIST');
  Four('hdrl');
  Four('avih'); D(56);
  D(Round(1000000/FPS)); D(Int64(FrameBytes)*FPS+Rate*Align); D(0);
  D($110); D(Frames); D(0); D(1+Ord(Samples>0)); D(FrameBytes);
  D(Width); D(Height); D(0); D(0); D(0); D(0);
  StreamList := BeginChunk('LIST');
  Four('strl');
  Four('strh'); D(56);
  Four('vids'); Four('DIB '); D(0); D(0); D(0);
  D(1); D(FPS); D(0); D(Frames); D(FrameBytes); D($FFFFFFFF); D(0);
  W(0); W(0); W(Width); W(Height);
  Four('strf'); D(40);
  D(40); D(Width); D(Height); W(1); W(24);
  D(0); D(FrameBytes); D(0); D(0); D(0); D(0);
  Finish(StreamList);
  if Samples>0 then
  begin
    StreamList := BeginChunk('LIST');
    Four('strl');
    Four('strh'); D(56);
    Four('auds'); D(0); D(0); D(0); D(0);
    D(Align); D(Rate*Align); D(0); D(Samples);
    D(((Rate+FPS-1) div FPS)*Align); D($FFFFFFFF); D(Align); D(0); D(0);
    Four('strf'); D(16);
    Output.WriteBuffer(PCM[20],16);
    Finish(StreamList);
  end;
  Finish(Main);
  Movie := BeginChunk('LIST');
  Four('movi');
end;

procedure TAVIWriter.Frame(Number: Integer; Image: TBitmap);
var
  Pixels: TBitmapData;
  X,Y,A,B: Integer;
  Color: Cardinal;
  Pad: Byte;
begin
  if Number=0 then Header(Image.Width,Image.Height);
  AddIndex('00db',FrameBytes);
  if not Image.Map(TMapAccess.Read,Pixels) then raise EInvalidOp.Create('Cannot map AVI frame');
  try
    for Y := Image.Height-1 downto 0 do
    begin
      for X := 0 to Image.Width-1 do
      begin
        Color := Pixels.GetPixel(X,Y);
        Move(Color,Row[X*3],3);
      end;
      Output.WriteBuffer(Row[0],Length(Row));
    end;
  finally
    Image.Unmap(Pixels);
  end;
  if Samples=0 then Exit;
  A := Min(Samples,Number*Rate div FPS)*Align;
  B := Min(Samples,(Number+1)*Rate div FPS)*Align;
  if B<=A then Exit;
  AddIndex('01wb',B-A);
  Output.WriteBuffer(PCM[44+A],B-A);
  Pad := 0;
  if Odd(B-A) then Output.WriteBuffer(Pad,1);
end;

procedure ExportMotionAVI(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline; const Wave: TBytes);
var
  AVI: TAVIWriter;
  Temp: string;
  Sound: TMotionAudio;
begin
  if (FPS<1) or (FPS>240) or (Duration<1) or (Duration>10000) then
    raise EArgumentException.Create('Invalid AVI duration or frame rate');
  Temp := FileName+'.'+TPath.GetRandomFileName+'.tmp';
  AVI := TAVIWriter.Create;
  try
    AVI.FPS := FPS;
    AVI.Frames := Duration;
    if Length(Wave)>0 then
    begin
      Sound := TMotionAudio.FromBytes(Wave);
      try
        AVI.PCM := Sound.WaveBytes;
      finally
        Sound.Free;
      end;
      AVI.Rate := PInteger(@AVI.PCM[24])^;
      AVI.Align := PWord(@AVI.PCM[32])^;
      AVI.Samples := Min(PInteger(@AVI.PCM[40])^ div AVI.Align,Duration*AVI.Rate div FPS);
    end;
    AVI.Index := TMemoryStream.Create;
    AVI.Output := TFileStream.Create(Temp,fmCreate);
    RenderMotionFrames(Tracks,Duration,Root,
      procedure(N: Integer; Image: TBitmap)
      begin
        AVI.Frame(N,Image);
      end);
    AVI.Finish(AVI.Movie);
    AVI.Four('idx1');
    AVI.D(AVI.Index.Size);
    AVI.Index.SaveToStream(AVI.Output);
    AVI.Finish(4);
    FreeAndNil(AVI.Output);
    if TFile.Exists(FileName) then TFile.Replace(Temp,FileName,'')
    else TFile.Move(Temp,FileName);
  finally
    AVI.Output.Free;
    AVI.Index.Free;
    AVI.Free;
    if TFile.Exists(Temp) then TFile.Delete(Temp);
  end;
end;

end.
