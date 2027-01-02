program MotionSceneTests;

{$APPTYPE CONSOLE}

uses
  System.Classes, System.SysUtils,
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas';

procedure Check(Value: Boolean; const Msg: string);
begin
  if not Value then raise Exception.Create(Msg);
end;

procedure Run;
var
  Labels: TStringList;
  Rows: TArray<TMotionScene>;
  A,B,I: Integer;
  Original: string;
begin
  Labels := TStringList.Create;
  try
    Labels.Add('Contact=20');
    Labels.Add('scene:out of range=60');
    Labels.Add('scene:broken=oops');
    Check(Length(MotionSceneList(Labels,60))=0,'invalid markers');
    I := StoreMotionScene(Labels,60,-1,' End ',59);
    StoreMotionScene(Labels,60,-1,'Intro',0);
    StoreMotionScene(Labels,60,-1,'Act 2',20);
    Rows := MotionSceneList(Labels,60);
    Check((Length(Rows)=3) and (Rows[0].Title='Intro') and
      (Rows[0].First=0) and (Rows[0].Last=19) and (Rows[1].Last=58) and
      (Rows[2].First=59) and (Rows[2].Last=59),'unordered markers');
    Check(TryMotionScene(Labels,60,' ACT 2 ',A,B) and (A=20) and (B=58),'lookup');
    Check(TryMotionScene(Labels,30,'Act 2',A,B) and (B=29),'duration change');
    StoreMotionScene(Labels,60,I,'Outro',50);
    Check(not TryMotionScene(Labels,60,'End',A,B),'old name');
    Check(TryMotionScene(Labels,60,'Outro',A,B) and (A=50) and (B=59),'edit');
    Original := Labels.Text;
    try
      StoreMotionScene(Labels,60,-1,'INTRO',3);
      Check(False,'duplicate name');
    except
      on EArgumentException do ;
    end;
    try
      StoreMotionScene(Labels,60,-1,'Another',20);
      Check(False,'duplicate start');
    except
      on EArgumentException do ;
    end;
    try
      StoreMotionScene(Labels,60,0,'Other',5);
      Check(False,'ordinary label overwritten');
    except
      on EArgumentException do ;
    end;
    Check(Labels.Text=Original,'failed edit changed labels');
    Labels.Delete(I);
    Check(TryMotionScene(Labels,60,'Act 2',A,B) and (B=59),'scene deletion');
    Labels.Add('Scene:ambiguous=20');
    Check(not TryMotionScene(Labels,60,'Act 2',A,B),'ambiguous marker');
    Check(Labels[0]='Contact=20','unrelated label');
  finally
    Labels.Free;
  end;
end;

begin
  try
    Run;
    Writeln('PASS MotionSceneTests');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
