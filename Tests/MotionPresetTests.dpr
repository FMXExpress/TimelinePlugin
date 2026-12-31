program MotionPresetTests;

{$APPTYPE CONSOLE}
{$R+}
{$Q+}

uses
  System.SysUtils,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionPresets in '..\TimeLineComponent\MotionPresets.pas';

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

procedure Run;
var
  A: TMotionChannel;
  P, Mid: TMotionPose;
  Kind: TMotionPreset;
  I: Integer;

  procedure ExpectInvalid(First, Last: Integer);
  begin
    try
      ApplyPreset(A, P, mpBounce, First, Last);
      Check(False, 'accepted invalid range');
    except
      on ERangeError do Check(A.Count = 0, 'partial edit after validation error');
    end;
  end;

begin
  P := TMotionPose.AtXY(180, 120);
  P.Angle := 35;
  P.ScaleX := -2;
  P.ScaleY := 0.5;
  P.Opacity := 0.75;
  A := TMotionChannel.Create;
  try
    ExpectInvalid(-1, 10);
    ExpectInvalid(0, MaxMotionFrames);
    ExpectInvalid(5, 3);
    ExpectInvalid(5, 7);
    for Kind := Low(TMotionPreset) to High(TMotionPreset) do
    begin
      ApplyPreset(A, P, Kind, 10, 22);
      Check(A.HasKey(10) and A.HasKey(22), PresetNames[Kind]);
      Check(A[A.Count - 1].Ease = meHold, 'final hold');
      Mid := A.Sample(16);
      case Kind of
        mpFadeIn: Check((A.Sample(10).Opacity = 0) and (Mid.Opacity = 0.375)
          and (A.Sample(22).Opacity = P.Opacity), 'fade in');
        mpFadeOut: Check((Mid.Opacity = 0.375) and (A.Sample(22).Opacity = 0), 'fade out');
        mpSlideIn: Check((A.Sample(10).X = 60) and (Mid.X = 150)
          and (A.Sample(22).X = P.X), 'slide in');
        mpPulse: Check((Mid.ScaleX < P.ScaleX) and (Mid.ScaleY > P.ScaleY)
          and (A.Sample(22).ScaleX = P.ScaleX), 'mirrored pulse');
        mpSpin: Check((Mid.Angle = 215) and (A.Sample(22).Angle = 395), 'spin');
        mpBounce: Check((A.Sample(14).Y = 56) and (A.Sample(18).Y = 120)
          and (A.Sample(20).Y = 104) and (A.Sample(22).Y = 120), 'bounce');
      end;
      A.DeleteRange(10, 22);
      ApplyPreset(A, P, Kind, MaxMotionFrames - 4, MaxMotionFrames - 1);
      Check(A.HasKey(MaxMotionFrames - 4) and A.HasKey(MaxMotionFrames - 1),
        'minimum span at upper boundary');
      for I := 1 to A.Count - 1 do
        Check(A[I-1].Frame < A[I].Frame, 'unordered keys');
      A.DeleteRange(MaxMotionFrames - 4, MaxMotionFrames - 1);
      Check(A.Count = 0, 'preset escaped selected range');
    end;
  finally
    A.Free;
  end;
end;

begin
  try
    Run;
    Writeln('PASS MotionPresetTests');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
