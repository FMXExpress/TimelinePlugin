program MotionBall;

uses
  System.StartUpCopy,
  FMX.Forms,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionBallForm in 'MotionBallForm.pas' {BallForm};

begin
  Application.Initialize;
  Application.CreateForm(TBallForm, BallForm);
  Application.Run;
end.
