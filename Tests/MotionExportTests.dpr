program MotionExportTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, FMX.Forms, FMX.Objects,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas',
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas',
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas',
  {$IFDEF MSWINDOWS}
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  {$ENDIF}
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionExport in '..\TimeLineComponent\MotionExport.pas';

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

procedure Run;
var
  Owner: TComponent;
  Root, Child: TMotionTimeline;
  Draft: TMotionTracks;
  Clip: TRectangle;
  Ball: TCircle;
  Caption: TText;
  T: TMotionTrack;
  P: TMotionPose;
  Name, SVG: string;
begin
  Name := System.IOUtils.TPath.GetTempFileName;
  Owner := TComponent.Create(nil);
  Draft := TMotionTracks.Create(nil);
  try
    Root := TMotionTimeline.Create(Owner);
    Child := TMotionTimeline.Create(Owner);
    Clip := TRectangle.Create(Owner);
    Clip.SetBounds(0,0,100,100);
    Root.Tracks.Bind(Clip).Mask := True;
    Caption := TText.Create(Owner);
    Caption.Text := '<script>&';
    Root.Tracks.Bind(Caption);
    Root.Tracks.Bind(TEllipse.Create(Owner)).Guide := True;
    Ball := TCircle.Create(Owner);
    Ball.Parent := Clip;
    Ball.SetBounds(0,0,20,20);
    T := Child.Tracks.Bind(Ball);
    T.Channel.Put(0,TMotionPose.AtXY(0,0),meHold);
    T.Channel.Put(1,TMotionPose.AtXY(30,0),meHold);
    Child.FrameCount := 2;
    Child.ParentStart := 1;
    Child.ParentTimeline := Root;
    Root.Loop := False;
    Root.Seek(2);
    Draft.Assign(Root.Tracks);
    ExportMotionSVG(Name,Draft,4,8,Root);
    SVG := TFile.ReadAllText(Name);
    Check(Pos('<clipPath',SVG)>0,'mask');
    Check(Pos('<ellipse',SVG)=0,'guide visible');
    Check(Pos('&lt;script&gt;&amp;',SVG)>0,'unsafe caption');
    Check(Pos('dur="0.5s" fill="freeze"',SVG)>0,'duration and loop');
    Check(Pos('values="10 10;10 10;40 10;10 10"',SVG)>0,'nested samples');
    Check((Root.CurrentFrame=2) and (Child.CurrentFrame=1) and
      (Ball.Position.X=30),'export changed runtime');
    Draft[0].PivotX := 0.25;
    Draft[0].PivotY := 0.75;
    Draft[0].OverridePivot := True;
    P := TMotionPose.AtXY(3,4);
    P.Angle := 30;
    P.ScaleX := 2;
    P.ScaleY := 0.5;
    Draft[0].Channel.Put(0,P,meHold);
    SVG := MotionSVGText(Draft,4,8,Root);
    Check(Pos('translate(28 79)',SVG)>0,'pivot position');
    Check(Pos('translate(-25 -75)',SVG)>0,'draft pivot');
    Check(not Root.Tracks[0].OverridePivot,'export modified source pivot');
    Draft[0].Hidden := True;
    ExportMotionSVG(Name,Draft,4,8,Root);
    SVG := TFile.ReadAllText(Name);
    Check(Pos('<circle',SVG)=0,'hidden parent leaked child');
    try
      ExportMotionSVG(Name,Draft,200001,8,Root);
      Check(False,'oversize export accepted');
    except
      on EArgumentException do ;
    end;
    Check(TFile.ReadAllText(Name)=SVG,'rejected export damaged file');
  finally
    Draft.Free;
    Owner.Free;
    TFile.Delete(Name);
  end;
end;

begin
  try
    Application.Initialize;
    Run;
    Writeln('PASS MotionExportTests');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName,': ',E.Message);
      ExitCode := 1;
    end;
  end;
end.
