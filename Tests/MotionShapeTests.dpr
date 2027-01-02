program MotionShapeTests;

{$APPTYPE CONSOLE}
{$R+}
{$Q+}

uses
  System.SysUtils, System.Types,
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas';

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

procedure Reject(const A,B: string; First,Last: Integer);
begin
  try
    ValidateMotionShape(A,B,First,Last);
    Check(False,'Invalid shape accepted');
  except
    on EMotionShapeError do ;
  end;
end;

procedure Run;
const
  A = '0,0 100,0 100,80 0,80';
  B = '50,0 100,40 50,80 0,40';
  C = '-1.5,0'#9'2,0'#13#10'0,3 ';
var
  Shape: TMotionPolygonTween;
  P: TArray<TPointF>;
  Many: string;
  I: Integer;
begin
  Shape := TMotionPolygonTween.Parse(A,B,10,20);
  Check(Shape.Path(0)='M 0 0 L 100 0 L 100 80 L 0 80 Z','hold before');
  Check(Shape.Path(10)=Shape.Path(0),'start');
  Check(Shape.Path(15)='M 25 0 L 100 20 L 75 80 L 0 60 Z','midpoint');
  Check(Shape.Path(20)='M 50 0 L 100 40 L 50 80 L 0 40 Z','end');
  Check(Shape.Path(21)=Shape.Path(20),'hold after');
  P := Shape.Points(10);
  P[0].X := 5;
  Check(Shape.Points(10)[0].X=0,'sample modified source');
  Check(MotionPolygon(C,C,0,1,1)='M -1.5 0 L 2 0 L 0 3 Z','invariant coordinates');
  P := MotionPolygonPoints(A,B,1,5,2);
  Check((Length(P)=4) and (P[0].X=12.5) and (P[1].Y=10),'quarter sample');
  Reject(A,B,-1,4);
  Reject(A,B,2,2);
  Reject(A,C,0,2);
  Reject('','',0,1);
  Reject('0,0 1,1','0,0 1,1',0,1);
  Reject('0,0 1,1 3,',C,0,1);
  Reject('0,0 1,1 3,4 Z',C,0,1);
  Reject('0,0 1,1 3,4"/><script>',C,0,1);
  Reject('NaN,0 0,1 2,3',C,0,1);
  Reject('1000001,0 0,1 2,3',C,0,1);
  Many := '';
  for I := 1 to 512 do Many := Many + '0,0 ';
  ValidateMotionShape(Many,Many,0,1);
  Reject(Many+'0,0',Many+'0,0',0,1);
end;

begin
  try
    Run;
    Writeln('PASS MotionShapeTests');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
