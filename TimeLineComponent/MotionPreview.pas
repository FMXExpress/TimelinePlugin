unit MotionPreview;

interface

uses
  System.Classes, FMX.Types, FMX.Forms, FMX.Controls, MotionTimeline;

type
  TMotionPreview = class(TComponent)
  private
    FWindow: TForm;
    FTargets: TArray<NativeUInt>;
    FVisuals: TArray<TControl>;
    FRadius: Integer;
    function GetVisible: Boolean;
    function NeedsRebuild(Tracks: TMotionTracks): Boolean;
    procedure Rebuild(Tracks: TMotionTracks);
    function CreateVisual(Source: TControl): TControl;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
    procedure ShowFrame(Tracks: TMotionTracks; Frame: Integer;
      SoloRow: Integer = -1; Ghosts: Integer = 0; Duration: Integer = 1000000);
    property Visible: Boolean read GetVisible;
  end;

implementation

uses
  System.SysUtils, FMX.Graphics, FMX.Objects, FMX.StdCtrls, MotionCore;

type
  TPreviewAccess = class(TControl);

destructor TMotionPreview.Destroy;
begin
  FreeAndNil(FWindow);
  inherited;
end;

procedure TMotionPreview.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = FWindow) then
  begin
    FWindow := nil;
    FRadius := 0;
    FTargets := nil;
    FVisuals := nil;
  end;
end;

function TMotionPreview.GetVisible: Boolean;
begin
  Result := Assigned(FWindow) and FWindow.Visible;
end;

function TMotionPreview.NeedsRebuild(Tracks: TMotionTracks): Boolean;
var
  I: Integer;
begin
  Result := True;
  if Length(FTargets) <> Tracks.Count then Exit;
  for I := 0 to Tracks.Count - 1 do
    if FTargets[I] <> NativeUInt(Tracks[I].Target) then Exit;
  Result := False;
end;

function TMotionPreview.CreateVisual(Source: TControl): TControl;
var
  Shape: TShape;
  CaptionText: TText;
begin
  // Do not stream a control, invoke its paint methods, or construct a custom
  // class. Only copy visual properties to known, inert FMX controls.
  Shape := nil;
  if Source.ClassType = TCircle then Shape := TCircle.Create(FWindow)
  else if Source.ClassType = TEllipse then Shape := TEllipse.Create(FWindow)
  else if Source.ClassType = TRectangle then
  begin
    Shape := TRectangle.Create(FWindow);
    TRectangle(Shape).XRadius := TRectangle(Source).XRadius;
    TRectangle(Shape).YRadius := TRectangle(Source).YRadius;
    TRectangle(Shape).Corners := TRectangle(Source).Corners;
    TRectangle(Shape).Sides := TRectangle(Source).Sides;
  end;
  if Assigned(Shape) then
  begin
    Shape.Fill.Assign(TShape(Source).Fill);
    Shape.Stroke.Assign(TShape(Source).Stroke);
    Result := Shape;
  end
  else if Source.ClassType = TImage then
  begin
    Result := TImage.Create(FWindow);
    TImage(Result).Bitmap.Assign(TImage(Source).Bitmap);
    TImage(Result).WrapMode := TImage(Source).WrapMode;
  end
  else if Source.ClassType = TButton then
  begin
    Result := TButton.Create(FWindow);
    TButton(Result).Text := TButton(Source).Text;
  end
  else if Source.ClassType = TLabel then
  begin
    Result := TLabel.Create(FWindow);
    TLabel(Result).Text := TLabel(Source).Text;
    TLabel(Result).TextSettings.Assign(TLabel(Source).TextSettings);
    TLabel(Result).StyledSettings := TLabel(Source).StyledSettings;
  end
  else if Source.ClassType = TText then
  begin
    Result := TText.Create(FWindow);
    TText(Result).Text := TText(Source).Text;
    TText(Result).TextSettings.Assign(TText(Source).TextSettings);
  end
  else
  begin
    Result := TRectangle.Create(FWindow);
    TRectangle(Result).Fill.Color := $FF41536B;
    TRectangle(Result).Stroke.Color := $FF95B6DE;
    CaptionText := TText.Create(Result);
    CaptionText.Parent := Result;
    CaptionText.Align := TAlignLayout.Client;
    CaptionText.TextSettings.FontColor := $FFFFFFFF;
    CaptionText.Text := Source.Name;
    CaptionText.HitTest := False;
  end;
  Result.Parent := FWindow;
  Result.HitTest := False;
  Result.Width := Source.Width;
  Result.Height := Source.Height;
  TPreviewAccess(Result).RotationCenter.Assign(TPreviewAccess(Source).RotationCenter);
end;

procedure TMotionPreview.Rebuild(Tracks: TMotionTracks);
var
  I, Slot, Stride: Integer;
  Source: TControl;
begin
  FTargets := nil;
  for I := 0 to High(FVisuals) do FVisuals[I].Free;
  FVisuals := nil;
  Stride := FRadius * 2 + 1;
  SetLength(FVisuals, Tracks.Count * Stride);
  SetLength(FTargets, Tracks.Count);
  try
    for I := 0 to Tracks.Count - 1 do
    begin
      Source := Tracks[I].Target;
      if Source = nil then Continue;
      // Layer each track's ghosts below its own current pose so an opaque
      // background on a lower track cannot cover the moving object's trail.
      for Slot := 0 to Stride - 1 do
      begin
        FVisuals[I * Stride + Slot] := CreateVisual(Source);
        TPreviewAccess(FVisuals[I * Stride + Slot]).Visible := False;
      end;
      // Keep identities for cache invalidation, never dereference saved sources.
      FTargets[I] := NativeUInt(Source);
    end;
  except
    FTargets := nil;
    raise;
  end;
end;

procedure TMotionPreview.ShowFrame(Tracks: TMotionTracks; Frame: Integer;
  SoloRow, Ghosts, Duration: Integer);
const
  Fade: array[0..2] of Single = (1.0, 0.35, 0.16);
var
  I, Distance, Base, Offset, SampleFrame, Side: Integer;
  Current, P, Nearer: TMotionPose;
  Stage: TForm;
  Track: TMotionTrack;

  function SamePose(const A, B: TMotionPose): Boolean;
  begin
    Result := A.Visible and B.Visible and (A.X = B.X) and (A.Y = B.Y) and
      (A.ScaleX = B.ScaleX) and (A.ScaleY = B.ScaleY) and
      (A.Angle = B.Angle) and (A.Opacity = B.Opacity);
  end;

  procedure DrawPose(Slot: Integer; const Pose: TMotionPose; Alpha: Single);
  var
    Visual: TPreviewAccess;
  begin
    Visual := TPreviewAccess(FVisuals[Slot]);
    Visual.Visible := Pose.Visible;
    if not Pose.Visible then Exit;
    Visual.Position.X := Pose.X;
    Visual.Position.Y := Pose.Y;
    Visual.Scale.X := Pose.ScaleX;
    Visual.Scale.Y := Pose.ScaleY;
    Visual.RotationAngle := Pose.Angle;
    Visual.Opacity := Pose.Opacity * Alpha;
  end;
begin
  if Tracks = nil then raise EArgumentNilException.Create('Tracks');
  if FWindow = nil then
  begin
    FWindow := TForm.CreateNew(nil);
    FWindow.FreeNotification(Self);
    FWindow.Caption := 'Motion preview';
    FWindow.ClientWidth := 640;
    FWindow.ClientHeight := 360;
    for I := 0 to Tracks.Count - 1 do
      if Assigned(Tracks[I].Target) and (Tracks[I].Target.Parent is TForm) then
      begin
        Stage := TForm(Tracks[I].Target.Parent);
        FWindow.ClientWidth := Stage.ClientWidth;
        FWindow.ClientHeight := Stage.ClientHeight;
        FWindow.Fill.Assign(Stage.Fill);
        Break;
      end;
  end;
  if Ghosts < 0 then Ghosts := 0;
  if Ghosts > High(Fade) then Ghosts := High(Fade);
  // Grow at most twice. Reuse and hide spare slots on subsequent toggles.
  if (Ghosts > FRadius) or NeedsRebuild(Tracks) then
  begin
    FRadius := Ghosts;
    Rebuild(Tracks);
  end;
  for I := 0 to Tracks.Count - 1 do
  begin
    Base := I * (2 * FRadius + 1) + 2 * FRadius;
    if FVisuals[Base] = nil then Continue;
    Track := Tracks[I];
    if (Track.Hidden and (Track.Channel.Count > 0)) or ((SoloRow >= 0) and (SoloRow <> I)) or
       (Frame < 0) or (Frame >= Duration) then
    begin
      for Offset := 0 to 2 * FRadius do TPreviewAccess(FVisuals[Base - Offset]).Visible := False;
      Continue;
    end;
    if Track.Channel.Count = 0 then Current := Track.Capture
    else Current := Track.Channel.Sample(Frame);
    DrawPose(Base, Current, Fade[0]);
    for Side := 0 to 1 do
    begin
      Nearer := Current;
      for Distance := 1 to FRadius do
      begin
        Offset := Distance * 2 - Side;
        SampleFrame := Frame + (Side * 2 - 1) * Distance;
        if (Distance > Ghosts) or (Track.Channel.Count = 0) or
           (SampleFrame < 0) or (SampleFrame >= Duration) then
        begin
          TPreviewAccess(FVisuals[Base - Offset]).Visible := False;
          Continue;
        end;
        P := Track.Channel.Sample(SampleFrame);
        // A held frame must not brighten a partially transparent object.
        if SamePose(Current, P) or SamePose(Nearer, P) then
          TPreviewAccess(FVisuals[Base - Offset]).Visible := False
        else DrawPose(Base - Offset, P, Fade[Distance]);
        Nearer := P;
      end;
    end;
  end;
  if not FWindow.Visible then FWindow.Show;
end;

end.
