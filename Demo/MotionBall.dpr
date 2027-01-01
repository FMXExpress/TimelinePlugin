program MotionBall;

uses
  System.StartUpCopy,
  FMX.Forms,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  {$IFDEF MSWINDOWS}
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  {$ENDIF}
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionBallForm in 'MotionBallForm.pas' {BallForm};

begin
  Application.Initialize;
  Application.CreateForm(TBallForm, BallForm);
  Application.Run;
end.
