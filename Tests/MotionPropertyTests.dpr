program MotionPropertyTests;

{$APPTYPE CONSOLE}
{$R+}
{$Q+}

uses
  System.SysUtils,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas';

procedure Check(OK: Boolean; const Msg: string);
begin
  if not OK then raise Exception.Create(Msg);
end;

procedure Reject(const Text: string);
begin
  try
    TMotionProperties.Create(Text).Free;
  except
    on EConvertError do Exit;
    on ERangeError do Exit;
  end;
  raise Exception.Create('Invalid key accepted: '+Text);
end;

procedure TestRetiming;
var
  A: TMotionProperties;
  Before: string;
  Original: Single;
begin
  A := TMotionProperties.Create('0:3:10;0:9:40;1:4:99');
  try
    Check((A.FirstIndex(0,-1)=0) and (A.FirstIndex(0,3)=0) and
      (A.FirstIndex(0,4)=1) and (A.FirstIndex(0,9)=1) and
      (A.FirstIndex(0,10)=2) and (A.FirstIndex(5,4)=0),'visible key bounds');
    Check((A.ValueAt(0,0)=10) and (A.ValueAt(0,6)=25) and
      (A.ValueAt(0,10)=40),'value sample and endpoint holds');
    try
      A.ValueAt(5,0);
      Check(False,'empty property sampled');
    except
      on ERangeError do ;
    end;
    Before := A.Encode;
    Check(not A.MoveKey(0,3,9,False),'move collision');
    Check(not A.MoveKey(0,9,3,True),'duplicate collision');
    Check(not A.MoveKey(0,3,3,False),'stationary drop');
    Check(not A.MoveKey(0,4,5,False),'missing source');
    Check(not A.MoveKey(5,0,1,True),'empty source');
    Check(not A.MoveKey(0,3,-1,False),'negative destination');
    Check(not A.MoveKey(0,3,MaxMotionFrames,True),'late destination');
    Check(A.Encode=Before,'rejected drop mutated keys');
    Check(A.MoveKey(0,3,MaxMotionFrames-1,False),'move to end');
    Check((A.KeyFrame(0,0)=9) and (A.KeyFrame(0,1)=MaxMotionFrames-1) and
      (A.ValueAt(0,MaxMotionFrames-1)=10),'forward move order');
    Check(A.MoveKey(0,MaxMotionFrames-1,0,False),'move to start');
    Check((A.KeyFrame(0,0)=0) and (A.KeyFrame(0,1)=9) and (A.Count(0)=2),
      'backward move order');
    Check(A.MoveKey(0,0,4,True),'duplicate onto other field time');
    Check((A.Count(0)=3) and A.HasKey(0,0) and (A.ValueAt(0,4)=10) and
      (A.ValueAt(1,4)=99),'duplicate and independent fields');
    Original := 0.123456789;
    A.Put(5,8,Original);
    Check(A.MoveKey(5,8,7,False) and (A.ValueAt(5,7)=Original) and
      not A.HasKey(5,8),'single key precision');
  finally
    A.Free;
  end;
end;

procedure Run;
var
  A, B: TMotionProperties;
  P: TMotionPose;
  Encoded: string;
begin
  A := TMotionProperties.Create('');
  try
    P := TMotionPose.AtXY(5,17);
    Check(A.Encode = '', 'empty encoding');
    A.Put(0,12,110);
    A.Put(0,2,10);
    A.Put(0,7,222);
    A.Put(0,7,60);
    A.Put(5,5,0);
    A.Put(5,9,1);
    A.Apply(0,P);
    Check((P.X=10) and (P.Y=17) and (P.Opacity=0),'first pose hold');
    A.Apply(6,P);
    Check((P.X=50) and (P.Y=17) and (P.Opacity=0.25),'independent timing');
    Check((A.Count(0)=3) and (A.KeyFrame(0,1)=7) and A.HasKey(0,7) and
      not A.HasKey(5,7),'ordered replacement');
    A.Remove(0,7);
    A.Remove(0,7);
    A.Remove(5,100);
    Check((A.Count(0)=2) and not A.HasKey(0,7),'remove');
    A.Put(1,3,-11);
    A.Put(2,1,-2);
    A.Put(3,1,0.75);
    A.Put(4,0,-90);
    A.Put(4,10,450);
    Encoded := A.Encode;
    Check(Pos('3:1:0.75',Encoded)>0,'invariant fraction');
    B := TMotionProperties.Create(Encoded);
    try
      Check(B.Encode=Encoded,'round trip');
      P.Visible := False;
      B.Apply(5,P);
      Check((P.X=40) and (P.Y=-11) and (P.Angle=180) and
        (P.ScaleX=-2) and (P.ScaleY=0.75) and (P.Opacity=0) and
        not P.Visible,'six fields and blank pose');
      B.Apply(MaxMotionFrames-1,P);
      Check((P.X=110) and (P.Angle=450) and (P.Opacity=1),'last pose hold');
      B.Remove(1,3);
      P.Y := 73;
      B.Apply(3,P);
      Check((P.Y=73) and (B.Count(1)=0),'last key removal restores base');
    finally
      B.Free;
    end;
    Reject('6:0:0');
    Reject('1:-1:0');
    Reject('0:1000000:0');
    Reject('5:0:1.01');
    Reject('2:0:bad');
    Reject('1:0:0;1:0:1');
    Reject('0:1:2;');
  finally
    A.Free;
  end;
end;

begin
  try
    TestRetiming;
    Run;
    Writeln('PASS MotionPropertyTests');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
