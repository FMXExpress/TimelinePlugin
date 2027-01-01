program MotionAudioTests;

{$APPTYPE CONSOLE}
{$R+}
{$Q+}

uses
  System.SysUtils, System.Classes,
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas';

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

procedure Run;
var
  Id: TGUID;
  FileName: string;
  Bytes: TMemoryStream;
  Wave: TMotionAudio;
  Data: TBytes;

  procedure Put32(Value: Cardinal);
  begin
    Bytes.WriteBuffer(Value,4);
  end;

  procedure Put16(Value: Word);
  begin
    Bytes.WriteBuffer(Value,2);
  end;

  procedure WriteWave(Channels, Bits: Integer);
  var
    Block: Integer;
  begin
    Block := Channels * (Bits div 8);
    Bytes.Clear;
    Put32($46464952);
    Put32(36 + 10 + Length(Data));
    Put32($45564157);
    Put32($4B4E554A); // odd-size JUNK with pad byte
    Put32(1);
    Put16(0);
    Put32($20746D66);
    Put32(16);
    Put16(1);
    Put16(Channels);
    Put32(8000);
    Put32(8000 * Block);
    Put16(Block);
    Put16(Bits);
    Put32($61746164);
    Put32(Length(Data));
    Bytes.WriteBuffer(Data[0],Length(Data));
    Bytes.SaveToFile(FileName);
  end;

  procedure Reject;
  begin
    try
      TMotionAudio.Create(FileName).Free;
      Check(False,'Malformed WAV accepted');
    except
      on EMotionAudioError do ;
    end;
  end;

begin
  Check(CreateGUID(Id) = 0,'test filename');
  FileName := GUIDToString(Id) + '.wav';
  Bytes := TMemoryStream.Create;
  try
    SetLength(Data,800);
    FillChar(Data[0],Length(Data),128);
    Data[400] := 64;
    Data[799] := 0;
    WriteWave(1,8);
    Wave := TMotionAudio.Create(FileName);
    try
      with TMotionAudio.FromBytes(Wave.WaveBytes) do
      try
        Check(Peak(1,20)=1,'embedded PCM round trip');
      finally
        Free;
      end;
      Check(Wave.Peak(0,20) = 0,'unsigned silence');
      Check(Wave.Peak(1,20) = 1,'full-scale negative');
      Check(Wave.Peak(2,40) = 0.5,'FPS change');
      Check(Wave.Peak(1,24) = 0.5,'fractional samples per frame');
      Check((Wave.Peak(-1,24) = 0) and (Wave.Peak(3,24) = 0) and
        (Wave.Peak(1,0) = 0), 'outside waveform');
      Wave.Sync(0,24,False);
      Wave.Sync(3,24,True);
      Check(Wave.LastError = '', 'silent sync needs no device');
    finally
      Wave.Free;
    end;
    FillChar(Data[0],Length(Data),0);
    Data[3] := 128;
    WriteWave(2,16);
    Wave := TMotionAudio.Create(FileName);
    try
      Check(Wave.Peak(0,80) = 1,'stereo right peak');
      Check(Wave.Peak(1,80) = 0,'signed silence');
    finally
      Wave.Free;
    end;
    Bytes.Size := Bytes.Size - 1;
    Bytes.SaveToFile(FileName);
    Reject;
    WriteWave(1,24);
    Reject;
    WriteWave(2,16);
    Bytes.Position := 42;
    Put16(0);
    Bytes.SaveToFile(FileName);
    Reject;
  finally
    Bytes.Free;
    DeleteFile(FileName);
  end;
end;

begin
  try
    Run;
    Writeln('PASS MotionAudioTests');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      Halt(1);
    end;
  end;
end.
