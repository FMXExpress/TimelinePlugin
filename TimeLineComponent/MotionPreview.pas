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
    function GetVisible: Boolean;
    function NeedsRebuild(Tracks: TMotionTracks): Boolean;
    procedure Rebuild(Tracks: TMotionTracks);
    function CreateVisual(Source: TControl): TControl;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
    procedure ShowFrame(Tracks: TMotionTracks; Frame: Integer);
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
  I: Integer;
  Source: TControl;
begin
  FTargets := nil;
  for I := 0 to High(FVisuals) do FVisuals[I].Free;
  FVisuals := nil;
  SetLength(FVisuals, Tracks.Count);
  SetLength(FTargets, Tracks.Count);
  try
    for I := 0 to Tracks.Count - 1 do
    begin
      Source := Tracks[I].Target;
      if Source = nil then Continue;
      FVisuals[I] := CreateVisual(Source);
      // Keep identities for cache invalidation, never dereference saved sources.
      FTargets[I] := NativeUInt(Source);
    end;
  except
    FTargets := nil;
    raise;
  end;
end;

procedure TMotionPreview.ShowFrame(Tracks: TMotionTracks; Frame: Integer);
var
  I: Integer;
  P: TMotionPose;
  Visual: TPreviewAccess;
  Stage: TForm;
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
  if NeedsRebuild(Tracks) then Rebuild(Tracks);
  for I := 0 to Tracks.Count - 1 do
  begin
    Visual := TPreviewAccess(FVisuals[I]);
    if Visual = nil then Continue;
    if Tracks[I].Channel.Count = 0 then P := Tracks[I].Capture
    else
    begin
      P := Tracks[I].Channel.Sample(Frame);
      if Tracks[I].Hidden then P.Visible := False;
    end;
    Visual.Visible := P.Visible;
    if not P.Visible then Continue;
    Visual.Position.X := P.X;
    Visual.Position.Y := P.Y;
    Visual.Scale.X := P.ScaleX;
    Visual.Scale.Y := P.ScaleY;
    Visual.RotationAngle := P.Angle;
    Visual.Opacity := P.Opacity;
  end;
  if not FWindow.Visible then FWindow.Show;
end;

end.
