program MotionAVITests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, FMX.Forms,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas',
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas',
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas',
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionGIF in '..\TimeLineComponent\MotionGIF.pas',
  MotionAVI in '..\TimeLineComponent\MotionAVI.pas';

procedure Run;
var
  Name: string;
  Line: TMotionTimeline;
  Data, Wave: TBytes;
  P, Start: Integer;
  procedure Check(OK: Boolean);
  begin
    if not OK then raise Exception.CreateFmt('Invalid AVI at %d',[P]);
  end;
  function Num(At: Integer): Integer;
  begin
    Check((At>=0) and (At+4<=Length(Data)));
    Result := PInteger(@Data[At])^;
  end;
  procedure Expect(const ID: AnsiString);
  begin
    Check(Num(P)=PInteger(@ID[1])^);
    Inc(P,4);
  end;
begin
  Name := TPath.GetTempFileName;
  Line := TMotionTimeline.Create(nil);
  try
    Wave := TBytes.Create(82,73,70,70,38,0,0,0,87,65,86,69,102,109,116,32,
      16,0,0,0,1,0,1,0,64,31,0,0,64,31,0,0,1,0,8,0,100,97,116,97,2,0,0,0,128,128);
    ExportMotionAVI(Name,Line.Tracks,2,24,Line,Wave);
    Data := TFile.ReadAllBytes(Name);
    P := 0;
    Expect('RIFF'); Check(Num(P)=Length(Data)-8); Inc(P,4);
    Expect('AVI '); Expect('LIST');
    Check((Num(48)=2) and (Num(56)=2));
    Inc(P,4+Num(P)); Expect('LIST'); Inc(P,4);
    Start := P;
    Expect('movi'); Expect('00db');
    Check(Num(P)=640*360*3);
    Inc(P,4+Num(P)); Expect('01wb');
    Check(Num(P)=2); Inc(P,6);
    Expect('00db'); Inc(P,4+Num(P));
    Expect('idx1'); Check(Num(P)=48); Inc(P,4);
    Expect('00db'); Check(Num(P+4)=4);
    Inc(P,12); Expect('01wb');
    P := Start+Num(P+4); Expect('01wb');
    ExportMotionAVI(Name,Line.Tracks,1,24,Line,nil);
    Data := TFile.ReadAllBytes(Name);
    Check((Num(48)=1) and (Num(56)=1));
    Check(Line.CurrentFrame=0);
  finally
    Line.Free;
    TFile.Delete(Name);
  end;
end;

begin
  try
    Application.Initialize;
    Run;
    Writeln('PASS MotionAVITests');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
