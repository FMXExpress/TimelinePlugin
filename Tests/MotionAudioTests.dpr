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
  Data, Edited, Mono: TBytes;
  Other: TMotionAudio;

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
      Mono := Wave.WaveBytes;
      Edited := Wave.EditWave(1,1,20,0.5,0,0);
      Check((Length(Edited)=444) and (Edited[44]=96) and (Edited[443]=64),
        'inclusive range and half gain');
      Edited := Wave.EditWave(1,1,24,1,0,0);
      Check((Length(Edited)=378) and (PCardinal(@Edited[40])^=333) and
        (Edited[44+67]=64) and (Edited[377]=0),'fractional frames and RIFF padding');
      TMotionAudio.FromBytes(Edited).Free;
      Edited := Wave.EditWave(1,20,20,1,1,1);
      Check((Edited[44]=128) and (Edited[443]=128),'fade endpoints and end clamp');
      Edited := Wave.MixWave(Wave,0,20,2);
      Check((Edited[44+400]=0) and (Edited[44+799]=0),'negative mix saturation');
      Edited := Wave.MixWave(Wave,3,20,1);
      Check((Length(Edited)=2044) and (Edited[44+799]=0) and
        (Edited[44+800]=128) and (Edited[44+1199]=128) and
        (Edited[44+1600]=64),'mix with silent gap');
      Check((Wave.Peak(1,20)=1) and (Wave.Peak(2,40)=0.5),'edits changed original');
      try
        Wave.EditWave(2,2,20,1,0,0);
        Check(False,'empty range accepted');
      except
        on EMotionAudioError do ;
      end;
      try
        Wave.MixWave(Wave,High(Integer),1,1);
        Check(False,'oversize mix accepted');
      except
        on EMotionAudioError do ;
      end;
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
      Edited := Wave.EditWave(0,0,80,0.5,0,0);
      Check((PSmallInt(@Edited[44])^=0) and (PSmallInt(@Edited[46])^=-16384),
        'signed stereo gain');
      Edited := Wave.MixWave(Wave,0,80,1);
      Check((PSmallInt(@Edited[44])^=0) and (PSmallInt(@Edited[46])^=-32768),
        'signed stereo saturation');
      Other := TMotionAudio.FromBytes(Mono);
      try
        try
          Wave.MixWave(Other,0,20,1);
          Check(False,'different formats accepted');
        except
          on EMotionAudioError do ;
        end;
      finally
        Other.Free;
      end;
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
