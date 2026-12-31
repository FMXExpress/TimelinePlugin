unit MotionBallForm;

interface

uses
  System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Objects,
  FMX.StdCtrls, FMX.Controls.Presentation, MotionTimeline;

type
  TBallForm = class(TForm)
    Ball: TCircle;
    FloorLine: TRectangle;
    PauseButton: TButton;
    ResumeButton: TButton;
    RestartButton: TButton;
    Motion: TMotionTimeline;
    procedure PauseButtonClick(Sender: TObject);
    procedure ResumeButtonClick(Sender: TObject);
    procedure RestartButtonClick(Sender: TObject);
  end;

var
  BallForm: TBallForm;

implementation

{$R *.fmx}

procedure TBallForm.PauseButtonClick(Sender: TObject);
begin
  Motion.Stop;
end;

procedure TBallForm.ResumeButtonClick(Sender: TObject);
begin
  Motion.Play;
end;

procedure TBallForm.RestartButtonClick(Sender: TObject);
begin
  Motion.Seek(0);
  Motion.Play;
end;

end.
