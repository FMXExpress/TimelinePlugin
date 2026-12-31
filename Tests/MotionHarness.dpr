program MotionHarness;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.Types, Winapi.Windows,
  FMX.Forms, FMX.Objects,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Graphics,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionCurveEditor in '..\TimeLineComponent\MotionCurveEditor.pas',
  MotionEditor in '..\TimeLineComponent\MotionEditor.pas';

type
  TDriver = class
    Timer: Vcl.ExtCtrls.TTimer;
    Pass: Integer;
    Failure: string;
    procedure Drive(Sender: TObject);
    procedure Run(Line: TMotionTimeline);
  end;

procedure Check(Condition: Boolean; const Reason: string);
begin
  if not Condition then raise Exception.Create(Reason);
end;

procedure Press(F: Vcl.Forms.TForm; const Title: string);
var
  I: Integer;
begin
  for I := 0 to F.ComponentCount - 1 do
    if (F.Components[I] is TButton) and (TButton(F.Components[I]).Caption = Title) then
    begin
      TButton(F.Components[I]).Click;
      Exit;
    end;
  raise Exception.Create('Button missing: ' + Title);
end;

procedure Snapshot(F: Vcl.Forms.TForm; const Name: string);
var
  B: Vcl.Graphics.TBitmap;
begin
  if not FindCmdLineSwitch('capture', True) then Exit;
  B := F.GetFormImage;
  try
    B.SaveToFile(Name + '.bmp');
  finally
    B.Free;
  end;
end;

procedure TDriver.Drive(Sender: TObject);
var
  F: Vcl.Forms.TForm;
  Grid, Stage: TPaintBox;
  procedure Gesture(Box: TPaintBox; X,Y,DX,DY: Integer);
  begin
    Box.OnMouseDown(Box, mbLeft, [ssLeft], X,Y);
    Box.OnMouseMove(Box, [ssLeft], X+DX,Y+DY);
    Box.OnMouseUp(Box, mbLeft, [], X+DX,Y+DY);
  end;
  procedure Key(Code: Word);
  begin
    F.OnKeyDown(F,Code,[]);
    Check(Code = 0, 'Shortcut ignored');
  end;
begin
  Timer.Enabled := False;
  F := Screen.ActiveForm;
  try
    Check(Assigned(F), 'No active window');
    if Pass = 2 then
    begin
      Check(F.Caption = 'Custom easing', 'Curve editor missing');
      Press(F,'Ease out');
      Snapshot(F,'curve');
      Press(F,'Apply');
      Exit;
    end;
    Grid := F.FindComponent('FrameGrid') as TPaintBox;
    Stage := F.FindComponent('MotionStage') as TPaintBox;
    Check(Assigned(Grid) and Assigned(Stage), 'Editor surfaces missing');
    Check((Grid.Width > 600) and (Grid.Height > 80) and (Stage.Height > 100),
      'Editor layout collapsed');
    F.Repaint;
    if Pass = 0 then
    begin
      Key(VK_F5);
      Press(F,'Drop track');
      Press(F,'Cancel');
      Exit;
    end;
    // At default zoom the first key is centered at x=156, y=39.
    Press(F,'Lock / free');
    Key(VK_F5);
    Press(F,'Lock / free');
    Gesture(Grid,156+16*10,39,0,0);
    Key(VK_F6);
    Gesture(Stage,80,80,35,20);
    Gesture(Grid,156+16*10,39,16*2,0);
    Press(F,'Undo');
    Press(F,'Redo');
    Gesture(Grid,156+16*15,39,0,0);
    Key(VK_F7);
    Key(VK_HOME);
    Pass := 2;
    Timer.Enabled := True;
    Press(F,'Edit curve...');
    Timer.Enabled := False;
    if Failure <> '' then raise Exception.Create(Failure);
    F.Repaint;
    Snapshot(F,'timeline');
    Press(F,'Apply');
  except
    on E: Exception do
    begin
      Failure := E.Message;
      if Assigned(F) then F.ModalResult := mrCancel;
    end;
  end;
end;

procedure TDriver.Run(Line: TMotionTimeline);
var
  A: TMotionChannel;
begin
  Timer := Vcl.ExtCtrls.TTimer.Create(nil);
  try
    Timer.Enabled := False;
    Timer.Interval := 250;
    Timer.OnTimer := Drive;
    Timer.Enabled := True;
    Check(not EditMotionTimeline(Line), 'Cancel committed');
    Check(Failure = '', Failure);
    Check((Line.FrameCount = 120) and (Line.Tracks.Count = 2), 'Cancel mutated source');
    Pass := 1;
    Timer.Enabled := True;
    if not EditMotionTimeline(Line) then
      raise Exception.Create('Apply failed: ' + Failure);
    Check(Line.FrameCount = 120, 'Locked edit changed duration');
    A := Line.Tracks[0].Channel;
    Check(A.HasKey(12) and not A.HasKey(10), 'Drag and redo');
    Check((A.Sample(12).X > 48) and (A.Sample(12).Y > 32), 'Stage drag');
    Check(A.HasKey(15) and not A.Sample(15).Visible, 'Blank key');
    Check((A[0].Ease = meCustom) and (Abs(A[0].Curve.X2 - 0.58) < 0.001), 'Custom ease');
    Writeln('PASS MotionHarness');
  finally
    Timer.Free;
  end;
end;

procedure Main;
var
  Owner: TComponent;
  Line: TMotionTimeline;
  Ball: TCircle;
  FloorLine: TRectangle;
  Track: TMotionTrack;
  Driver: TDriver;
begin
  Vcl.Forms.Application.Initialize;
  Owner := TComponent.Create(nil);
  try
    Ball := TCircle.Create(Owner);
    Ball.Name := 'Ball';
    Ball.SetBounds(48,32,48,48);
    FloorLine := TRectangle.Create(Owner);
    FloorLine.Name := 'Ground';
    FloorLine.SetBounds(32,300,576,2);
    Line := TMotionTimeline.Create(Owner);
    Line.Name := 'Harness';
    Track := Line.Tracks.Bind(Ball);
    Track.Channel.Put(0,Track.Capture,meIn);
    Track.Channel.Put(30,TMotionPose.AtXY(296,252),meOut);
    Track.Channel.Put(60,TMotionPose.AtXY(544,32),meIn);
    Track.Channel.Put(90,TMotionPose.AtXY(296,252),meOut);
    Track.Channel.Put(119,Track.Capture,meHold);
    Line.Tracks.Bind(FloorLine);
    if FindCmdLineSwitch('test',True) then
    begin
      Driver := TDriver.Create;
      try
        Driver.Run(Line);
      finally
        Driver.Free;
      end;
    end
    else if EditMotionTimeline(Line) then
      Writeln('Applied to the in-memory sample');
  finally
    Owner.Free;
  end;
end;

begin
  try
    Main;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
