program MotionClipTests;

{$APPTYPE CONSOLE}
{$R+}
{$Q+}

uses
  System.SysUtils, System.Classes,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionClips in '..\TimeLineComponent\MotionClips.pas';

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

procedure Run;
var
  A, B: TMotionChannel;
  P: TMotionPose;
  C: TMotionCurve;
  Path: string;
  Id: TGUID;
  Bytes: TMemoryStream;

  procedure Reject;
  begin
    try
      LoadMotionClip(Path, B);
      Check(False, 'corrupt clip accepted');
    except
      on EMotionClipError do Check(B.Count = 0, 'partial load');
    end;
  end;

  procedure Corrupt(Offset: Integer; Value: Cardinal);
  var
    Old: Cardinal;
  begin
    Bytes.Position := Offset;
    Bytes.ReadBuffer(Old, SizeOf(Old));
    Bytes.Position := Offset;
    Bytes.WriteBuffer(Value, SizeOf(Value));
    Bytes.SaveToFile(Path);
    Reject;
    Bytes.Position := Offset;
    Bytes.WriteBuffer(Old, SizeOf(Old));
  end;

begin
  Check(CreateGUID(Id) = 0, 'test filename');
  Path := GUIDToString(Id) + '.motionclip';
  A := TMotionChannel.Create;
  B := TMotionChannel.Create;
  Bytes := TMemoryStream.Create;
  try
    P := TMotionPose.AtXY(-10, 50);
    P.ScaleX := -2;
    P.ScaleY := 0.5;
    P.Angle := 17;
    P.Opacity := 0.75;
    C := TMotionCurve.Standard;
    C.X1 := 0.625;
    A.Put(0, P, meHold);
    A.PutCustom(12, P, C);
    A.SetBend(12, 22, -40);
    A.Put(20, TMotionPose.AtXY(80, 100), meLinear);
    P.Visible := False;
    A.Put(25, P, meHold);
    A.Put(31, P, meOut);
    SaveMotionClip(Path, A, 10, 30);
    try
      SaveMotionClip(Path, A, 13, 19);
      Check(False, 'selection with no authored keys accepted');
    except
      on EMotionClipError do ;
    end;
    Check(LoadMotionClip(Path, B) = 21, 'duration with trailing gap');
    Check((B.Count = 3) and not B.Sample(1).Visible and B.HasKey(2)
      and B.HasKey(10) and B.HasKey(15) and not B.Sample(20).Visible,
      'frame offsets and blank keys');
    Check((B[0].Pose.ScaleX = -2) and (B[0].Pose.ScaleY = 0.5) and
      (B[0].Pose.Angle = 17) and (B[0].Pose.Opacity = 0.75), 'pose fields');
    Check((B[0].Ease = meCustom) and (B[0].Curve.X1 = 0.625) and
      B[0].Curved and (B[0].BendX = 22) and (B[0].BendY = -40)
      and (B.Sample(6).Y = A.Sample(16).Y), 'curve and motion path');
    try
      LoadMotionClip(Path, B);
      Check(False, 'nonempty destination accepted');
    except
      on EMotionClipError do Check(B.Count = 3, 'existing keys lost');
    end;
    B.DeleteRange(0, MaxMotionFrames - 1);
    Bytes.LoadFromFile(Path);
    Check(Bytes.Size = 12 + 3 * 56, 'MCL1 size');
    Corrupt(0, 0);
    Corrupt(4, MaxMotionFrames + 1);
    Corrupt(8, 100001);
    Corrupt(12 + 56, 2); // duplicate frame after a valid first key
    Corrupt(12 + 112, 21); // last key outside duration
    Corrupt(12 + 4, 255); // unknown easing
    Corrupt(12 + 8, $7FC00000); // NaN position
    Corrupt(12 + 32, $40000000); // curve X1 = 2
    Bytes.Size := Bytes.Size - 1;
    Bytes.SaveToFile(Path);
    Reject;
  finally
    DeleteFile(Path);
    Bytes.Free;
    B.Free;
    A.Free;
  end;
end;

begin
  try
    Run;
    Writeln('PASS MotionClipTests');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
