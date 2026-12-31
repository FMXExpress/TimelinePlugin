program MotionTests;

{$APPTYPE CONSOLE}
{$R+}
{$Q+}

uses
  System.SysUtils, System.Classes,
  MotionCore in '..\TimeLineComponent\MotionCore.pas';

procedure Check(Ok: Boolean; const Reason: string);
begin
  if not Ok then raise Exception.Create(Reason);
end;

procedure Run;
var
  A, B: TMotionChannel;
  P: TMotionPose;
  S: TMemoryStream;
  W: TWriter;
  R: TReader;
  I: Integer;
begin
  A := TMotionChannel.Create;
  B := TMotionChannel.Create;
  S := TMemoryStream.Create;
  try
    Check(not A.Sample(0).Visible, 'empty channel');
    P := TMotionPose.AtXY(100,200);
    P.Angle := 180;
    P.ScaleY := 3;
    P.Opacity := 0;
    A.Put(20,P,meHold);
    A.Put(10,TMotionPose.AtXY(0,0),meLinear);
    Check(not A.Sample(9).Visible, 'before first key');
    Check(A.Find(20) = 1, 'exact boundary');
    P := A.Sample(15);
    Check((P.X = 50) and (P.Y = 100) and (P.Angle = 90) and
      (P.ScaleY = 2) and (P.Opacity = 0.5), 'all channels');
    Check(A.Sample(999999).X = 100, 'hold through end');
    A.Put(10,A[0].Pose,meIn);
    Check((A.Count = 2) and (A.Sample(15).X = 25), 'replace, ease in');
    A.Put(10,A[0].Pose,meOut);
    Check(A.Sample(15).X = 75, 'ease out');
    A.Put(10,A[0].Pose,meInOut);
    Check(A.Sample(15).X = 50, 'smooth midpoint');
    A.InsertHold(10);
    Check(A[1].Frame = 21, 'extend');
    P.Visible := False;
    A.Put(17,P,meHold);
    Check(A.Sample(16).X = 0, 'no tween into blank');
    Check(not A.Sample(20).Visible, 'blank holds');
    Check(A.Sample(21).Visible, 'resume');
    B.Assign(A);
    A.Remove(17);
    Check((B.Count = 3) and (A.Count = 2), 'independent undo snapshot');
    W := TWriter.Create(S,1024);
    try
      B.WriteKeys(W);
    finally
      W.Free;
    end;
    S.Position := 0;
    R := TReader.Create(S,1024);
    try
      A.ReadKeys(R);
    finally
      R.Free;
    end;
    Check((A.Count = 3) and (A[0].Ease = meInOut) and
      not A.Sample(17).Visible and (A.Sample(21).Y = 200), 'stream round trip');
    for I := 1 to 9999 do A.Put(I*100,TMotionPose.AtXY(I,0),meHold);
    for I := 9999 downto 1 do Check(A.Sample(I*100+99).X = I, 'reverse seek');
    Check(A.Count = 10002, 'sparse storage');
    try
      A.Put(MaxMotionFrames,P,meHold);
      Check(False,'upper bound');
    except
      on ERangeError do ;
    end;
  finally
    S.Free;
    B.Free;
    A.Free;
  end;
end;

begin
  try
    Run;
    Writeln('PASS MotionTests');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
