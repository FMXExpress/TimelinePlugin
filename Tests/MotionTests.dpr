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

procedure TestPlaybackRange;
var
  R: TMotionRange;
begin
  R.Reset(120);
  Check((R.First = 0) and (R.Last = 119), 'full range');
  Check(R.FrameAt(119, 41, 24) = 119, 'clock before next tick');
  Check(R.FrameAt(119, 42, 24) = 0, 'clock wraps at first tick');
  R.First := 10;
  R.Last := 15;
  Check(R.FrameAt(9, 0, 24) = 10, 'start before selection');
  Check(R.FrameAt(20, 125, 24) = 13, 'start after selection');
  Check(R.FrameAt(12, 125, 24) = 15, 'inclusive end');
  Check(R.FrameAt(12, 250, 24) = 12, 'resume within loop');
  Check(R.FrameAt(10, High(Int64), 240) = R.FrameAt(10, High(Int64) mod 6000, 240),
    'long clock avoids overflow');
  R.Clamp(12);
  Check((R.First = 10) and (R.Last = 11), 'clip end');
  R.Clamp(5);
  Check((R.First = 4) and (R.Last = 4) and (R.FrameAt(0, 1200, 60) = 4),
    'single frame after shrink');
  R.First := -1;
  R.Last := 100;
  R.Clamp(8);
  Check((R.First = 0) and (R.Last = 7), 'clamp both boundaries');
  try
    R.Reset(0);
    Check(False, 'empty duration accepted');
  except
    on ERangeError do ;
  end;
end;

procedure TestKeyBlocks;
var
  Rows, ShortRows: TMotionChannels;
  A, B: TMotionChannel;
  Block: TMotionBlock;
  Blank: TMotionPose;
  I: Integer;
begin
  SetLength(Rows, 3);
  try
    for I := 0 to High(Rows) do Rows[I] := TMotionChannel.Create;
    A := Rows[0];
    B := Rows[2]; // Keep the empty middle track in the selection.
    A.Put(1, TMotionPose.AtXY(1, 0), meHold);
    A.Put(3, TMotionPose.AtXY(30, 0), meIn);
    A.Put(5, TMotionPose.AtXY(50, 0), meOut);
    B.Put(4, TMotionPose.AtXY(40, 0), meLinear);
    Blank := TMotionPose.AtXY(60, 0);
    Blank.Visible := False;
    B.Put(6, Blank, meHold);
    Block := TMotionBlock.Create(Rows, 2, 7);
    try
      Check((Block.Count = 4) and (Block.Width = 6) and (Block.Height = 3),
        'selection includes leading and trailing space and empty tracks');
      Check(not Block.CanPlace(Rows, 4, 20), 'overlapping copy would replace a key');
      B.Put(8, TMotionPose.AtXY(80, 0), meHold);
      Check(not Block.Place(Rows, 4, 20, 2), 'last row collision blocks the move');
      Check((A.Count = 3) and A.HasKey(3) and (A.Sample(5).X = 50) and
        (B.Count = 3) and B.HasKey(4) and (B.Sample(8).X = 80),
        'collision leaves every source and destination intact');
      B.Remove(8);
      Check(Block.Place(Rows, 4, 20, 2), 'overlapping move right');
      Check(A.HasKey(1) and not A.HasKey(3) and (A.Sample(5).X = 30) and
        (A.Sample(7).X = 50) and (A[1].Ease = meIn) and (A[2].Ease = meOut),
        'move preserves neighbors, poses and ease');
      Check((Rows[1].Count = 0) and B.HasKey(6) and B.HasKey(8) and
        not B.Sample(8).Visible, 'blank and empty track preserved');
      Check(Block.Place(Rows, 2, 20, 4), 'overlapping move left');
      Check((A.Sample(3).X = 30) and (B.Sample(4).X = 40), 'round-trip retiming');

      SetLength(ShortRows, 1);
      ShortRows[0] := A;
      Check(not Block.Place(ShortRows, 10, 20), 'too few destination tracks');
      Check(not Block.Place(Rows, -1, 20), 'left boundary');
      Check(not Block.Place(Rows, 15, 20), 'right boundary includes trailing gap');
      A.Put(16, TMotionPose.AtXY(160, 0), meHold);
      Check(Block.Place(Rows, 14, 20), 'copy ending at final frame');
      Check(A.HasKey(3) and (A.Sample(15).X = 30) and (A.Sample(16).X = 160)
        and (A.Sample(17).X = 50) and B.HasKey(18) and not B.Sample(18).Visible,
        'duplicate keeps originals and does not overwrite gaps');
      Check(not Block.Place(Rows, 14, 20), 'duplicate collision');

      for I := 0 to High(Rows) do Rows[I].DeleteRange(2, 7);
      Check((A.Count = 4) and (B.Count = 2) and A.HasKey(1), 'cut only selected keys');
      A.Remove(1);
      Check(not Block.Place(Rows, 0, 20, 2), 'missing source invalidates move');
      Check(Block.Place(Rows, 0, 20), 'paste at zero after cut');
      Check((A.Sample(1).X = 30) and (B.Sample(2).X = 40) and B.HasKey(4),
        'clipboard retains independent copies and relative offsets');
    finally
      Block.Free;
    end;
    Block := TMotionBlock.Create(Rows, 8, 10);
    try
      Check((Block.Count = 0) and not Block.Place(Rows, 0, 20),
        'selection without authored keys cannot be pasted');
    finally
      Block.Free;
    end;
  finally
    for I := 0 to High(Rows) do Rows[I].Free;
  end;
end;

procedure TestCustomCurve;
var
  A: TMotionChannel;
  Rows: TMotionChannels;
  Block: TMotionBlock;
  Curve: TMotionCurve;
  S: TMemoryStream;
  W: TWriter;
  R: TReader;
  procedure Reload;
  begin
    S.Position := 0;
    R := TReader.Create(S, 1024);
    try
      A.ReadKeys(R);
    finally
      R.Free;
    end;
  end;
begin
  A := TMotionChannel.Create;
  S := TMemoryStream.Create;
  try
    Curve := TMotionCurve.Standard;
    Check(Curve.IsValid and (Curve.Evaluate(0) = 0) and (Curve.Evaluate(1) = 1),
      'custom endpoints');
    Curve.X1 := 1;
    Curve.X2 := 0;
    Curve.Y1 := 0;
    Curve.Y2 := 1;
    Check(Abs(Curve.Evaluate(0.5) - 0.5) < 0.00001, 'flat time derivative');
    Curve.X1 := 0;
    // x(u) = u^3. At time 1/8 the curve parameter is 1/2.
    A.PutCustom(0, TMotionPose.AtXY(0, 0), Curve);
    A.Put(8, TMotionPose.AtXY(100, 100), meHold);
    Check(Abs(A.Sample(1).X - 50) < 0.0001, 'solve curve time coordinate');
    A.Put(0, TMotionPose.AtXY(0, 2), meCustom);
    A.Put(4, A.Sample(4), meCustom);
    Check((A[0].Curve.X1 = 0) and (A[1].Curve.X2 = 0), 'retain and inherit curve');
    A.Remove(4);
    Curve.Y1 := -1;
    try
      A.PutCustom(0, TMotionPose.AtXY(4, 4), Curve);
      Check(False, 'out-of-bounds control point accepted');
    except
      on ERangeError do ;
    end;
    Check(A.Sample(0).Y = 2, 'invalid curve kept original pose');
    SetLength(Rows, 1);
    Rows[0] := A;
    Block := TMotionBlock.Create(Rows, 0, 8);
    try
      Check(Block.Place(Rows, 16, 32), 'duplicate custom tween');
      Check(Block.Place(Rows, 18, 32, 16), 'move custom tween');
      Check(Abs(A.Sample(19).X - 50) < 0.0001, 'custom easing after move');
    finally
      Block.Free;
    end;
    W := TWriter.Create(S, 1024);
    try
      A.WriteKeys(W);
    finally
      W.Free;
    end;
    Reload;
    Check((A.Count = 4) and (A[2].Ease = meCustom) and (A[3].Ease = meHold)
      and (Abs(A.Sample(19).X - 50) < 0.0001), 'mixed version 2 stream');
    S.Clear;
    W := TWriter.Create(S, 1024);
    try
      W.WriteListBegin;
      W.WriteInteger(1);
      W.WriteInteger(5);
      W.WriteInteger(4);
      W.WriteBoolean(True);
      W.WriteFloat(12);
      W.WriteFloat(34);
      W.WriteFloat(0);
      W.WriteFloat(1);
      W.WriteFloat(1);
      W.WriteFloat(1);
      W.WriteListEnd;
    finally
      W.Free;
    end;
    Reload;
    Check((A.Count = 1) and (A[0].Ease = meInOut) and (A.Sample(5).Y = 34),
      'version 1 stream compatibility');
  finally
    S.Free;
    A.Free;
  end;
end;

procedure TestMotionPath;
var
  A: TMotionChannel;
  P: TMotionPose;
  Curve: TMotionCurve;
  Rows: TMotionChannels;
  Block: TMotionBlock;
  procedure RoundTrip(ExpectedVersion: Integer);
  var
    S: TMemoryStream;
    W: TWriter;
    R: TReader;
  begin
    S := TMemoryStream.Create;
    try
      W := TWriter.Create(S, 1024);
      try
        A.WriteKeys(W);
      finally
        W.Free;
      end;
      S.Position := 0;
      R := TReader.Create(S, 1024);
      try
        R.ReadListBegin;
        Check(R.ReadInteger = ExpectedVersion, 'minimal path format version');
      finally
        R.Free;
      end;
      S.Position := 0;
      R := TReader.Create(S, 1024);
      try
        A.ReadKeys(R);
      finally
        R.Free;
      end;
    finally
      S.Free;
    end;
  end;
begin
  A := TMotionChannel.Create;
  try
    A.Put(0, TMotionPose.AtXY(0, 0), meLinear);
    P := TMotionPose.AtXY(80, 40);
    P.Angle := 90;
    A.Put(8, P, meHold);
    A.SetBend(0, 8, -24);
    P := A.Sample(4);
    Check((P.X = 48) and (P.Y = -4) and (P.Angle = 45), 'path midpoint');
    Check((A.Sample(0).X = 0) and (A.Sample(8).Y = 40), 'fixed path endpoints');
    try
      A.SetBend(1, 0, 0);
      Check(False, 'non-key bend accepted');
    except
      on ERangeError do ;
    end;
    A.Put(0, A[0].Pose, meIn);
    P := A.Sample(4);
    Check((P.X = 26) and (P.Y = -8), 'path uses eased time');
    A.Put(0, A[0].Pose, meHold);
    Check(A.Sample(4).X = 0, 'hold ignores path');
    Curve := TMotionCurve.Standard;
    Curve.X1 := 0;
    Curve.X2 := 0;
    Curve.Y1 := 0;
    A.PutCustom(0, A[0].Pose, Curve);
    Check(Abs(A.Sample(1).Y + 4) < 0.0001, 'custom ease preserves bend');
    SetLength(Rows, 1);
    Rows[0] := A;
    Block := TMotionBlock.Create(Rows, 0, 8);
    try
      Check(Block.Place(Rows, 12, 24), 'copy path');
      Check(Block.Place(Rows, 13, 24, 12), 'move path');
    finally
      Block.Free;
    end;
    RoundTrip(3);
    Check((A.Count = 4) and A[2].Curved and not A[3].Curved and
      (Abs(A.Sample(14).X - 48) < 0.0001) and (A[2].BendY = -24),
      'mixed custom curve and path stream');
    A.SetBend(0, 0, 0);
    A.SetBend(13, 0, 0);
    RoundTrip(2);
    Check(not A[0].Curved and (Abs(A.Sample(1).Y - 20) < 0.0001), 'clear path');
    A.DeleteRange(13, 21);
    A.Put(0, A[0].Pose, meLinear);
    RoundTrip(1);
    Check(not A[0].Curved and (A.Sample(4).Y = 20), 'plain track keeps v1');
  finally
    A.Free;
  end;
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
    TestPlaybackRange;
    TestKeyBlocks;
    TestCustomCurve;
    TestMotionPath;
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
