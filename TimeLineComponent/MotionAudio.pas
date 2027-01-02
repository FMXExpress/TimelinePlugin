unit MotionAudio;

interface

uses
  System.Classes, System.SysUtils, Winapi.Windows, Winapi.MMSystem;

type
  EMotionAudioError = class(Exception);

  // Editor-owned PCM buffer. No process-wide playback or shared device state.
  TMotionAudio = class
  private
    FFileName, FLastError: string;
    FFormat: TWaveFormatEx;
    FPCM: TBytes;
    FPeaks: TArray<Integer>;
    FPeakFPS, FFirst, FLast, FRate: Integer;
    FStarted: UInt64;
    FDevice: HWAVEOUT;
    FHeader: TWaveHdr;
    FPrepared: Boolean;
    function NewWave(N: Integer): TBytes;
    procedure Load(S: TStream);
    procedure Stop;
    function Check(Code: Cardinal): Boolean;
    function Offset(Frame: Int64; FPS: Integer): Integer;
  public
    constructor Create(const FileName: string);
    constructor FromBytes(const Data: TBytes);
    function WaveBytes: TBytes;
    // New buffers, no changes to the playing source. All frame ranges are inclusive.
    function EditWave(First, Last, FPS: Integer; Gain: Single;
      FadeIn, FadeOut: Integer): TBytes;
    function MixWave(Overlay: TMotionAudio; StartFrame, FPS: Integer;
      Gain: Single): TBytes;
    destructor Destroy; override;
    procedure Sync(Frame, FPS: Integer; Playing: Boolean);
    function Peak(Frame, FPS: Integer): Single;
    property FileName: string read FFileName;
    property LastError: string read FLastError;
  end;

implementation

uses System.Math;

const
  MaxBytes = 128 * 1024 * 1024;

procedure Require(Valid: Boolean; const MessageText: string);
begin
  if not Valid then raise EMotionAudioError.Create(MessageText);
end;

constructor TMotionAudio.Create(const FileName: string);
var
  S: TFileStream;
begin
  inherited Create;
  FFileName := ExpandFileName(FileName);
  S := TFileStream.Create(FFileName, fmOpenRead or fmShareDenyWrite);
  try
    Load(S);
  finally
    S.Free;
  end;
end;

constructor TMotionAudio.FromBytes(const Data: TBytes);
var
  S: TBytesStream;
begin
  inherited Create;
  FFileName := 'Embedded.wav';
  S := TBytesStream.Create(Data);
  try
    Load(S);
  finally
    S.Free;
  end;
end;

function TMotionAudio.NewWave(N: Integer): TBytes;
begin
  // Emit only PCM and its format. Do not embed filenames or RIFF metadata.
  Result := nil;
  SetLength(Result,44+N+(N and 1));
  PCardinal(@Result[0])^ := $46464952;
  PCardinal(@Result[4])^ := Length(Result)-8;
  PCardinal(@Result[8])^ := $45564157;
  PCardinal(@Result[12])^ := $20746D66;
  PCardinal(@Result[16])^ := 16;
  Move(FFormat,Result[20],16);
  PCardinal(@Result[36])^ := $61746164;
  PCardinal(@Result[40])^ := N;
end;

function TMotionAudio.WaveBytes: TBytes;
begin
  Result := NewWave(Length(FPCM));
  Move(FPCM[0],Result[44],Length(FPCM));
end;

procedure CheckEdit(FPS: Integer; Gain: Single);
begin
  Require((FPS >= 1) and (FPS <= 240),'Expected 1 to 240 fps');
  Require(not IsNan(Gain) and not IsInfinite(Gain) and (Gain >= 0),
    'Gain must be a finite nonnegative multiplier');
end;

function SampleAt(const PCM: TBytes; I, Size: Integer): Integer; inline;
begin
  if Size = 1 then Result := Integer(PCM[I])-128
  else Result := PSmallInt(@PCM[I])^;
end;

procedure StoreSample(var PCM: TBytes; I, Size: Integer; V: Double); inline;
begin
  if Size = 1 then PCM[I] := Byte(Round(EnsureRange(V,-128.0,127.0))+128)
  else PSmallInt(@PCM[I])^ := SmallInt(Round(EnsureRange(V,-32768.0,32767.0)));
end;

function TMotionAudio.EditWave(First, Last, FPS: Integer; Gain: Single;
  FadeIn, FadeOut: Integer): TBytes;
var
  Start, N, I, J, Block, Size, Count, InSamples, OutSamples: Integer;
  Factor: Double;
begin
  CheckEdit(FPS,Gain);
  Require((First >= 0) and (Last >= First),'Invalid WAV selection');
  Require((FadeIn >= 0) and (FadeOut >= 0),'Fade lengths must be nonnegative');
  Start := Offset(First,FPS);
  N := Offset(Int64(Last)+1,FPS)-Start;
  Require(N > 0,'Selection begins after the audio ends');
  Result := NewWave(N);
  if (Gain = 1) and (FadeIn = 0) and (FadeOut = 0) then
  begin
    Move(FPCM[Start],Result[44],N);
    Exit;
  end;
  Block := FFormat.nBlockAlign;
  Size := FFormat.wBitsPerSample div 8;
  Count := N div Block;
  InSamples := Min(N,Offset(FadeIn,FPS)) div Block;
  OutSamples := Min(N,Offset(FadeOut,FPS)) div Block;
  // Both channels use the same envelope. Overlapping fades multiply.
  for I := 0 to Count-1 do
  begin
    Factor := Gain;
    if I < InSamples then Factor := Factor*I/Max(1,InSamples-1);
    if Count-1-I < OutSamples then
      Factor := Factor*(Count-1-I)/Max(1,OutSamples-1);
    J := I*Block;
    StoreSample(Result,44+J,Size,SampleAt(FPCM,Start+J,Size)*Factor);
    if FFormat.nChannels = 2 then
      StoreSample(Result,44+J+Size,Size,SampleAt(FPCM,Start+J+Size,Size)*Factor);
  end;
end;

function TMotionAudio.MixWave(Overlay: TMotionAudio; StartFrame, FPS: Integer;
  Gain: Single): TBytes;
var
  AtByte: Int64;
  Start, N, I, Size, Silence: Integer;
begin
  CheckEdit(FPS,Gain);
  Require(Assigned(Overlay),'Choose an overlay WAV');
  Require(StartFrame >= 0,'Invalid overlay start');
  Require((FFormat.nChannels = Overlay.FFormat.nChannels) and
    (FFormat.nSamplesPerSec = Overlay.FFormat.nSamplesPerSec) and
    (FFormat.wBitsPerSample = Overlay.FFormat.wBitsPerSample),
    'Both WAV files must have the same sample rate, channel count and bit depth');
  AtByte := (Int64(StartFrame)*FFormat.nSamplesPerSec div FPS)*FFormat.nBlockAlign;
  Require(AtByte+Length(Overlay.FPCM) <= MaxBytes,'Mixed audio exceeds 128 MiB');
  Start := Integer(AtByte);
  N := Max(Length(FPCM),Start+Length(Overlay.FPCM));
  Result := NewWave(N);
  Move(FPCM[0],Result[44],Length(FPCM));
  Size := FFormat.wBitsPerSample div 8;
  if Size = 1 then Silence := 128 else Silence := 0;
  if N > Length(FPCM) then
    FillChar(Result[44+Length(FPCM)],N-Length(FPCM),Silence);
  I := 0;
  while I < Length(Overlay.FPCM) do
  begin
    StoreSample(Result,44+Start+I,Size,SampleAt(Result,44+Start+I,Size) +
      SampleAt(Overlay.FPCM,I,Size)*Double(Gain));
    Inc(I,Size);
  end;
end;

procedure TMotionAudio.Load(S: TStream);
var
  Limit, Next, DataStart: Int64;
  Tag, Size, DataSize: Cardinal;
  HaveFormat: Boolean;
  function ReadDWord: Cardinal;
  begin
    S.ReadBuffer(Result, SizeOf(Result));
  end;
begin
    Require(S.Size >= 12, 'Incomplete WAV header');
    Require(ReadDWord = $46464952, 'Expected RIFF file');
    Limit := Int64(ReadDWord) + 8;
    Require((Limit >= 12) and (Limit <= S.Size) and (Limit <= MaxBytes + 1048576),
      'Invalid WAV size or file exceeds 128 MiB of audio plus 1 MiB of metadata');
    Require(ReadDWord = $45564157, 'Expected WAVE file');
    DataSize := 0;
    DataStart := 0;
    HaveFormat := False;
    while S.Position < Limit do
    begin
      Require(S.Position + 8 <= Limit, 'Truncated WAV chunk header');
      Tag := ReadDWord;
      Size := ReadDWord;
      Next := S.Position + Size + (Size and 1);
      Require(Next <= Limit, 'Truncated WAV chunk');
      case Tag of
        $20746D66: // fmt
          begin
            Require(not HaveFormat and (Size >= 16), 'Invalid WAV format chunk');
            S.ReadBuffer(FFormat, 16);
            HaveFormat := True;
          end;
        $61746164: // data
          begin
            Require((DataStart = 0) and (Size > 0) and (Size <= MaxBytes),
              'Expected one nonempty audio chunk up to 128 MiB');
            DataSize := Size;
            DataStart := S.Position;
          end;
      end;
      S.Position := Next;
    end;
    Require(HaveFormat and (DataSize > 0), 'Missing WAV format or audio');
    Require((FFormat.wFormatTag = WAVE_FORMAT_PCM) and
      (FFormat.nChannels in [1,2]) and (FFormat.wBitsPerSample in [8,16]) and
      (FFormat.nSamplesPerSec >= 8000) and (FFormat.nSamplesPerSec <= 192000),
      'Choose an 8 or 16 bit PCM WAV, mono or stereo, 8 to 192 kHz');
    Require((FFormat.nBlockAlign = FFormat.nChannels * (FFormat.wBitsPerSample div 8)) and
      (FFormat.nAvgBytesPerSec = FFormat.nSamplesPerSec * FFormat.nBlockAlign),
      'Invalid PCM block alignment or byte rate');
    Require(DataSize mod FFormat.nBlockAlign = 0, 'Partial PCM sample');
    S.Position := DataStart;
    SetLength(FPCM, DataSize);
    S.ReadBuffer(FPCM[0], DataSize);
end;

destructor TMotionAudio.Destroy;
begin
  Stop;
  if FDevice <> 0 then waveOutClose(FDevice);
  inherited;
end;

function TMotionAudio.Offset(Frame: Int64; FPS: Integer): Integer;
var
  Bytes: Int64;
begin
  Bytes := ((Frame * FFormat.nSamplesPerSec) div FPS) * FFormat.nBlockAlign;
  if Bytes >= Length(FPCM) then Exit(Length(FPCM));
  Result := Integer(Bytes);
end;

function TMotionAudio.Peak(Frame, FPS: Integer): Single;
var
  I, Limit, V, Maximum: Integer;
begin
  Result := 0;
  if (Frame < 0) or (FPS < 1) or (FPS > 240) then Exit;
  I := Offset(Frame,FPS);
  if I = Length(FPCM) then Exit;
  // Cache only peaks requested by painting. Zero is the uncomputed sentinel.
  if FPS <> FPeakFPS then
  begin
    FPeaks := nil;
    SetLength(FPeaks, (Int64(Length(FPCM)) * FPS) div FFormat.nAvgBytesPerSec + 1);
    FPeakFPS := FPS;
  end;
  if FPeaks[Frame] = 0 then
  begin
    Limit := Offset(Int64(Frame) + 1,FPS);
    Maximum := 0;
    while I < Limit do
    begin
      if FFormat.wBitsPerSample = 8 then
      begin
        V := (Integer(FPCM[I]) - 128) * 256;
        Inc(I);
      end
      else
      begin
        V := PSmallInt(@FPCM[I])^;
        Inc(I,2);
      end;
      if Abs(V) > Maximum then Maximum := Abs(V);
    end;
    FPeaks[Frame] := Maximum + 1;
  end;
  Result := (FPeaks[Frame] - 1) / 32768;
end;

function TMotionAudio.Check(Code: Cardinal): Boolean;
begin
  Result := Code = MMSYSERR_NOERROR;
  if not Result then FLastError := Format('WAV playback failed (WinMM %d)', [Code]);
end;

procedure TMotionAudio.Stop;
begin
  if not FPrepared then Exit;
  waveOutReset(FDevice);
  waveOutUnprepareHeader(FDevice,@FHeader,SizeOf(FHeader));
  FPrepared := False;
end;

procedure TMotionAudio.Sync(Frame, FPS: Integer; Playing: Boolean);
var
  StartByte: Integer;
  Elapsed: Int64;
begin
  if not Playing or (Frame < 0) or (FPS < 1) or (FPS > 240) then
  begin
    Stop;
    FLastError := '';
    Exit;
  end;
  if FLastError <> '' then Exit;
  StartByte := Offset(Frame,FPS);
  if StartByte = Length(FPCM) then
  begin
    Stop;
    Exit;
  end;
  if FPrepared and (FPS = FRate) and (Frame >= FLast) then
  begin
    Elapsed := Int64(GetTickCount64 - FStarted);
    // Frame quantization allows one frame of slack plus timer jitter.
    if Abs(Int64(Frame - FFirst) * 1000 - Elapsed * FPS) <= 1000 + 35 * FPS then
    begin
      FLast := Frame;
      Exit;
    end;
  end;
  Stop;
  if FDevice = 0 then
    if not Check(waveOutOpen(@FDevice,WAVE_MAPPER,@FFormat,0,0,CALLBACK_NULL)) then Exit;
  FillChar(FHeader,SizeOf(FHeader),0);
  FHeader.lpData := PAnsiChar(@FPCM[StartByte]);
  FHeader.dwBufferLength := Length(FPCM) - StartByte;
  if not Check(waveOutPrepareHeader(FDevice,@FHeader,SizeOf(FHeader))) then Exit;
  FPrepared := True;
  FStarted := GetTickCount64;
  FFirst := Frame;
  FLast := Frame;
  FRate := FPS;
  if not Check(waveOutWrite(FDevice,@FHeader,SizeOf(FHeader))) then Stop;
end;

end.
