unit MotionPreview;

interface

uses
  System.Classes, FMX.Types, FMX.Forms, FMX.Controls, MotionTimeline;

type
  TMotionPreview = class(TComponent)
  private type
    TFrameSamples = array[-2..2] of Integer;
    TPreviewRow = record
      Track: TMotionTrack;
      Frames: TFrameSamples;
    end;
  private
    FWindow: TForm;
    FTargets, FParents: TArray<NativeUInt>;
    FMasks: TArray<Boolean>;
    FSolo: Boolean;
    FVisuals: TArray<TControl>;
    FRadius: Integer;
    function GetVisible: Boolean;
    function NeedsRebuild(const Rows: TArray<TPreviewRow>): Boolean;
    procedure Rebuild(const Rows: TArray<TPreviewRow>);
    function CreateVisual(Source: TControl): TControl;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
    procedure ShowFrame(Tracks: TMotionTracks; Frame: Integer;
      SoloRow: Integer = -1; Ghosts: Integer = 0; Duration: Integer = 1000000;
      Root: TMotionTimeline = nil);
    property Visible: Boolean read GetVisible;
  end;

implementation

uses
  System.SysUtils, System.Generics.Collections, FMX.Graphics, FMX.Objects, FMX.StdCtrls, MotionCore;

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
    FParents := nil;
    FMasks := nil;
    FVisuals := nil;
  end;
end;

function TMotionPreview.GetVisible: Boolean;
begin
  Result := Assigned(FWindow) and FWindow.Visible;
end;

function TMotionPreview.NeedsRebuild(const Rows: TArray<TPreviewRow>): Boolean;
var
  I: Integer;
begin
  Result := True;
  if Length(FTargets) <> Length(Rows) then Exit;
  for I := 0 to Length(Rows) - 1 do
  begin
    if FTargets[I] <> NativeUInt(Rows[I].Track.Target) then Exit;
    if FMasks[I] <> Rows[I].Track.Mask then Exit;
    if (FTargets[I] <> 0) and
       (FParents[I] <> NativeUInt(Rows[I].Track.Target.Parent)) then Exit;
  end;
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
  if Source.ClassType = TPath then
  begin
    Shape := TPath.Create(FWindow);
    TPath(Shape).WrapMode := TPath(Source).WrapMode;
  end
  else if Source.ClassType = TCircle then Shape := TCircle.Create(FWindow)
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
end;

procedure TMotionPreview.Rebuild(const Rows: TArray<TPreviewRow>);
var
  I, Slot, Stride, ParentRow: Integer;
  Masks: TDictionary<TFmxObject, Integer>;
  Source: TControl;
begin
  FTargets := nil;
  // A visual may itself parent another visual. Detach all children before
  // freeing any parent so the FMX object tree cannot dispose them twice.
  for I := 0 to High(FVisuals) do
    if Assigned(FVisuals[I]) then FVisuals[I].Parent := nil;
  for I := 0 to High(FVisuals) do FVisuals[I].Free;
  FVisuals := nil;
  Stride := FRadius * 2 + 1;
  SetLength(FVisuals, Length(Rows) * Stride);
  SetLength(FTargets, Length(Rows));
  SetLength(FParents, Length(Rows));
  SetLength(FMasks, Length(Rows));
  try
    for I := 0 to Length(Rows) - 1 do
    begin
      FMasks[I] := Rows[I].Track.Mask;
      Source := Rows[I].Track.Target;
      if Source = nil then Continue;
      // Layer each track's ghosts below its own current pose so an opaque
      // background on a lower track cannot cover the moving object's trail.
      for Slot := 0 to Stride - 1 do
      begin
        FVisuals[I * Stride + Slot] := CreateVisual(Source);
        TPreviewAccess(FVisuals[I * Stride + Slot]).Visible := False;
        if FMasks[I] then TPreviewAccess(FVisuals[I * Stride + Slot]).ClipChildren := True;
      end;
      // Keep identities for cache invalidation, never dereference saved sources.
      FTargets[I] := NativeUInt(Source);
      FParents[I] := NativeUInt(Source.Parent);
    end;
    // Solo isolates the selected track even if its usual parent is hidden.
    if FSolo then Exit;
    Masks := TDictionary<TFmxObject, Integer>.Create;
    try
      for I := 0 to High(Rows) do
        if FMasks[I] and (FTargets[I] <> 0) then Masks.AddOrSetValue(Rows[I].Track.Target,I);
      if Masks.Count = 0 then Exit;
      for I := 0 to High(Rows) do
      begin
        Source := Rows[I].Track.Target;
        if (Source = nil) or (Source.Parent = nil) or
           not Masks.TryGetValue(Source.Parent, ParentRow) then Continue;
        // Clip onion outlines in the current mask's local space. Held
        // masks have no translucent copy, so their ghosts cannot host them.
        for Slot := 0 to Stride - 1 do
          FVisuals[I * Stride + Slot].Parent := FVisuals[(ParentRow + 1) * Stride - 1];
      end;
    finally
      Masks.Free;
    end;
  except
    FTargets := nil;
    raise;
  end;
end;

procedure TMotionPreview.ShowFrame(Tracks: TMotionTracks; Frame: Integer;
  SoloRow, Ghosts, Duration: Integer; Root: TMotionTimeline);
const
  Fade: array[0..2] of Single = (1.0, 0.35, 0.16);
var
  I, Distance, Base, Offset, SampleFrame, Side: Integer;
  Current, P, Nearer: TMotionPose;
  Stage: TForm;
  Track: TMotionTrack;

  Channel: TMotionChannel;
  Rows: TArray<TPreviewRow>;
  RowCount: Integer;
  RootFrames: TFrameSamples;
  ByTarget: TDictionary<TControl, Integer>;

  procedure Collect(Line: TMotionTimeline; Layers: TMotionTracks;
    const Samples: TFrameSamples);
  var
    J, Delta, Slot: Integer;
    Child: TMotionTimeline;
    ChildFrames: TFrameSamples;
    Layer: TMotionTrack;
  begin
    for J := 0 to Layers.Count - 1 do
    begin
      Layer := Layers[J];
      // Mirror ApplyFrame in depth-first order. For a shared control only
      // the last animated track writes a pose. Preserve its original z slot.
      if Assigned(ByTarget) and Assigned(Layer.Target) and
         ByTarget.TryGetValue(Layer.Target, Slot) then
      begin
        if Layer.EffectiveChannel.Count = 0 then Continue;
      end
      else
      begin
        Slot := RowCount;
        Inc(RowCount);
        if RowCount > Length(Rows) then SetLength(Rows, RowCount * 2);
        if Assigned(ByTarget) and Assigned(Layer.Target) then
          ByTarget.Add(Layer.Target, Slot);
      end;
      Rows[Slot].Track := Layer;
      Rows[Slot].Frames := Samples;
    end;
    if (Line = nil) or (SoloRow >= 0) then Exit;
    for J := 0 to Line.ChildCount - 1 do
    begin
      Child := Line.ChildAt(J);
      // Map each ghost independently across loop boundaries and holds.
      for Delta := Low(Samples) to High(Samples) do
        if Samples[Delta] < 0 then ChildFrames[Delta] := -1
        else ChildFrames[Delta] := Child.MapParentFrame(Samples[Delta]);
      Collect(Child, Child.Tracks, ChildFrames);
    end;
  end;

  function SamePose(const A, B: TMotionPose): Boolean;
  begin
    Result := A.Visible and B.Visible and (A.X = B.X) and (A.Y = B.Y) and
      (A.ScaleX = B.ScaleX) and (A.ScaleY = B.ScaleY) and
      (A.Angle = B.Angle) and (A.Opacity = B.Opacity);
  end;

  procedure DrawPose(Slot: Integer; const Pose: TMotionPose; Alpha: Single; Local: Integer);
  var
    Visual: TPreviewAccess;
  begin
    Visual := TPreviewAccess(FVisuals[Slot]);
    Visual.Visible := Pose.Visible;
    if not Pose.Visible then Exit;
    // Cached visuals and onion copies follow the draft, even when the target
    // identity stays the same across an edit, Undo or Revert.
    Visual.RotationCenter.X := Track.EffectivePivotX;
    Visual.RotationCenter.Y := Track.EffectivePivotY;
    if FVisuals[Slot] is TPath then
      if Track.Morph <> '' then TPath(FVisuals[Slot]).Data.Data := Track.PolygonPath(Local)
      else TPath(FVisuals[Slot]).Data.Assign(TPath(Track.Target).Data);
    Visual.Position.X := Pose.X;
    Visual.Position.Y := Pose.Y;
    Visual.Scale.X := Pose.ScaleX;
    Visual.Scale.Y := Pose.ScaleY;
    Visual.RotationAngle := Pose.Angle;
    Visual.Opacity := Pose.Opacity * Alpha;
  end;
begin
  if Tracks = nil then raise EArgumentNilException.Create('Tracks');
  if Ghosts < 0 then Ghosts := 0;
  if Ghosts > High(Fade) then Ghosts := High(Fade);
  for I := Low(RootFrames) to High(RootFrames) do
    if (Abs(I) > Ghosts) or (Frame < 0) or (Frame >= Duration) or
       (Frame + I < 0) or (Frame + I >= Duration) then RootFrames[I] := -1
    else RootFrames[I] := Frame + I;
  RowCount := 0;
  SetLength(Rows, Tracks.Count);
  ByTarget := nil;
  if Assigned(Root) and (SoloRow < 0) and (Root.ChildCount > 0) then
    ByTarget := TDictionary<TControl, Integer>.Create;
  try
    Collect(Root, Tracks, RootFrames);
    SetLength(Rows, RowCount);
  finally
    ByTarget.Free;
  end;
  if FWindow = nil then
  begin
    FWindow := TForm.CreateNew(nil);
    FWindow.FreeNotification(Self);
    FWindow.Caption := 'Motion preview';
    FWindow.ClientWidth := 640;
    FWindow.ClientHeight := 360;
    for I := 0 to Length(Rows) - 1 do
      if Assigned(Rows[I].Track.Target) and (Rows[I].Track.Target.Parent is TForm) then
      begin
        Stage := TForm(Rows[I].Track.Target.Parent);
        FWindow.ClientWidth := Stage.ClientWidth;
        FWindow.ClientHeight := Stage.ClientHeight;
        FWindow.Fill.Assign(Stage.Fill);
        Break;
      end;
  end;
  // Grow at most twice. Reuse and hide spare slots on subsequent toggles.
  if (Ghosts > FRadius) or (FSolo <> (SoloRow >= 0)) or NeedsRebuild(Rows) then
  begin
    FSolo := SoloRow >= 0;
    FRadius := Ghosts;
    Rebuild(Rows);
  end;
  for I := 0 to Length(Rows) - 1 do
  begin
    Base := I * (2 * FRadius + 1) + 2 * FRadius;
    if FVisuals[Base] = nil then Continue;
    Track := Rows[I].Track;
    Channel := Track.EffectiveChannel;
    if Track.Guide or (Track.Hidden and (Channel.Count > 0)) or ((SoloRow >= 0) and (SoloRow <> I)) or
       (Frame < 0) or (Frame >= Duration) then
    begin
      for Offset := 0 to 2 * FRadius do TPreviewAccess(FVisuals[Base - Offset]).Visible := False;
      Continue;
    end;
    if Channel.Count = 0 then Current := Track.Capture
    else Current := Track.SamplePose(Rows[I].Frames[0]);
    DrawPose(Base, Current, Fade[0], Rows[I].Frames[0]);
    for Side := 0 to 1 do
    begin
      Nearer := Current;
      for Distance := 1 to FRadius do
      begin
        Offset := Distance * 2 - Side;
        SampleFrame := Rows[I].Frames[(Side * 2 - 1) * Distance];
        if (Distance > Ghosts) or (Channel.Count = 0) or
           (SampleFrame < 0) then
        begin
          TPreviewAccess(FVisuals[Base - Offset]).Visible := False;
          Continue;
        end;
        P := Track.SamplePose(SampleFrame);
        // A held frame must not brighten a partially transparent object.
        if (Track.Morph='') and (SamePose(Current, P) or SamePose(Nearer, P)) then
          TPreviewAccess(FVisuals[Base - Offset]).Visible := False
        else DrawPose(Base - Offset, P, Fade[Distance], SampleFrame);
        Nearer := P;
      end;
    end;
  end;
  if not FWindow.Visible then FWindow.Show;
end;

end.
