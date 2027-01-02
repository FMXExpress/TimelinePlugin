unit MotionSymbols;

interface

uses FMX.Controls, MotionTimeline;

// Call on the UI thread. Host owns the stopped instance. Free the instance
// to remove its visual tree early. Definition retains ownership of its keys.
function InstantiateMotionSymbol(Definition: TMotionTimeline;
  Host: TControl): TMotionTimeline;

implementation

uses
  System.Classes, System.SysUtils, System.Generics.Collections,
  FMX.Types, FMX.Layouts, FMX.Objects, FMX.Graphics, FMX.StdCtrls, MotionCore;

type
  TAccess = class(TControl);

function CopyVisual(Source: TControl; Owner: TComponent): TControl;
var
  R: TRectangle;
begin
  // Exact classes only. Never stream a component or clone handlers or actions.
  if Source.ClassType = TLayout then Result := TLayout.Create(Owner)
  else if Source.ClassType = TPath then
  begin
    Result := TPath.Create(Owner);
    TPath(Result).Data.Assign(TPath(Source).Data);
    TPath(Result).WrapMode := TPath(Source).WrapMode;
  end
  else if Source.ClassType = TCircle then Result := TCircle.Create(Owner)
  else if Source.ClassType = TEllipse then Result := TEllipse.Create(Owner)
  else if Source.ClassType = TRectangle then
  begin
    R := TRectangle.Create(Owner);
    R.XRadius := TRectangle(Source).XRadius;
    R.YRadius := TRectangle(Source).YRadius;
    R.Corners := TRectangle(Source).Corners;
    R.Sides := TRectangle(Source).Sides;
    Result := R;
  end
  else if Source.ClassType = TImage then
  begin
    Result := TImage.Create(Owner);
    TImage(Result).Bitmap.Assign(TImage(Source).Bitmap);
    TImage(Result).WrapMode := TImage(Source).WrapMode;
  end
  else if Source.ClassType = TText then
  begin
    Result := TText.Create(Owner);
    TText(Result).Text := TText(Source).Text;
    TText(Result).TextSettings.Assign(TText(Source).TextSettings);
  end
  else if Source.ClassType = TLabel then
  begin
    Result := TLabel.Create(Owner);
    TLabel(Result).Text := TLabel(Source).Text;
    TLabel(Result).TextSettings.Assign(TLabel(Source).TextSettings);
    TLabel(Result).StyledSettings := TLabel(Source).StyledSettings;
  end
  else if Source.ClassType = TButton then
  begin
    Result := TButton.Create(Owner);
    TButton(Result).Text := TButton(Source).Text;
  end
  else raise EArgumentException.Create('Unsupported symbol control ' + Source.ClassName);

  if Result is TShape then
  begin
    TShape(Result).Fill.Assign(TShape(Source).Fill);
    TShape(Result).Stroke.Assign(TShape(Source).Stroke);
  end;
  Result.SetBounds(Source.Position.X,Source.Position.Y,Source.Width,Source.Height);
  TAccess(Result).RotationCenter.Assign(TAccess(Source).RotationCenter);
  TAccess(Result).Scale.Assign(TAccess(Source).Scale);
  TAccess(Result).RotationAngle := TAccess(Source).RotationAngle;
  TAccess(Result).ClipChildren := TAccess(Source).ClipChildren;
  Result.Opacity := Source.Opacity;
  Result.Visible := Source.Visible;
  Result.HitTest := False;
end;

function InstantiateMotionSymbol(Definition: TMotionTimeline;
  Host: TControl): TMotionTimeline;
var
  Instance: TMotionTimeline;
  Originals, Roots: TList<TControl>;
  Copies: TDictionary<TControl,TControl>;
  C: TControl;
  Ancestor: TFmxObject;

  procedure Collect(Line: TMotionTimeline; Depth: Integer);
  var
    I: Integer;
    T: TMotionTrack;
  begin
    if Depth > 64 then raise ERangeError.Create('Symbol timeline tree too deep');
    for I := 0 to Line.Tracks.Count-1 do
    begin
      T := Line.Tracks[I];
      if (T.Target = nil) or (T.SourceTimeline <> nil) or
         (T.Channel.Count = 0) or (Trim(T.TrackName) = '') then
        raise EArgumentException.Create('Symbol tracks require a target, name and local keys');
      if not Copies.ContainsKey(T.Target) then
      begin
        Originals.Add(T.Target);
        Copies.Add(T.Target,nil);
      end;
    end;
    for I := 0 to Line.ChildCount-1 do Collect(Line.ChildAt(I),Depth+1);
  end;

  procedure CopyTree(Source, Parent: TControl; Depth: Integer);
  var
    Dest, Sub: TControl;
    I: Integer;
  begin
    if Depth > 64 then raise ERangeError.Create('Symbol visual tree too deep');
    if Source = Host then raise EArgumentException.Create('Host inside symbol definition');
    Dest := CopyVisual(Source,Instance);
    Copies.AddOrSetValue(Source,Dest);
    if Parent <> nil then Dest.Parent := Parent else Roots.Add(Dest);
    for I := 0 to Source.ControlsCount-1 do
    begin
      Sub := Source.Controls[I];
      // FMX creates private style controls on demand. Do not copy them.
      if TAccess(Sub).Stored or Copies.ContainsKey(Sub) then CopyTree(Sub,Dest,Depth+1);
    end;
  end;

  procedure Populate(Source, Dest: TMotionTimeline);
  var
    I: Integer;
    Item, Linked: TMotionTrack;
    Child: TMotionTimeline;
  begin
    Dest.FPS := Source.FPS;
    Dest.FrameCount := Source.FrameCount;
    Dest.Loop := Source.Loop;
    Dest.FrameLabels.Assign(Source.FrameLabels);
    Dest.ParentStart := Source.ParentStart;
    Dest.ChildMode := Source.ChildMode;
    Dest.FixedFrame := Source.FixedFrame;
    for I := 0 to Source.Tracks.Count-1 do
    begin
      Item := Source.Tracks[I];
      Linked := TMotionTrack(Dest.Tracks.Add);
      Linked.Target := Copies[Item.Target];
      if Linked.Target = nil then raise EArgumentException.Create('Unreachable symbol control');
      Linked.TrackName := Item.TrackName;
      Linked.PropertyKeys := Item.PropertyKeys;
      Linked.Morph := Item.Morph;
      Linked.Folder := Item.Folder;
      Linked.Hidden := Item.Hidden;
      Linked.Locked := Item.Locked;
      Linked.Guide := Item.Guide;
      Linked.Mask := Item.Mask;
      Linked.PivotX := Item.PivotX;
      Linked.PivotY := Item.PivotY;
      Linked.OverridePivot := Item.OverridePivot;
      Linked.Channel.Assign(Item.Channel);
      Linked.SourceTrackName := Item.TrackName;
      Linked.SourceTimeline := Source;
      if Linked.EffectiveChannel <> Item.Channel then
        raise EArgumentException.Create('Duplicate symbol track name ' + Item.TrackName);
    end;
    for I := 0 to Source.ChildCount-1 do
    begin
      Child := TMotionTimeline.Create(Dest);
      Populate(Source.ChildAt(I),Child);
      Child.ParentTimeline := Dest;
    end;
  end;

begin
  if Definition = nil then raise EArgumentNilException.Create('Definition');
  if Host = nil then raise EArgumentNilException.Create('Host');
  if (csDestroying in Host.ComponentState) or (csDestroying in Definition.ComponentState) then
    raise EArgumentException.Create('Cannot instantiate a closing symbol or host');
  Originals := nil;
  Roots := nil;
  Copies := nil;
  Instance := TMotionTimeline.Create(Host);
  try
    try
      Originals := TList<TControl>.Create;
      Roots := TList<TControl>.Create;
      Copies := TDictionary<TControl,TControl>.Create;
      Collect(Definition,0);
      if Originals.Count = 0 then raise EArgumentException.Create('Empty symbol');
      // Discover roots independently of track order. Intervening untracked
      // containers and decorative descendants keep their local coordinates.
      for C in Originals do
      begin
        Ancestor := C.Parent;
        while Assigned(Ancestor) do
        begin
          if (Ancestor is TControl) and Copies.ContainsKey(TControl(Ancestor)) then Break;
          Ancestor := Ancestor.Parent;
        end;
        if Ancestor = nil then CopyTree(C,nil,0);
      end;
      Populate(Definition,Instance);
      Instance.Seek(0);
      for C in Roots do C.Parent := Host;
      Result := Instance;
    except
      Instance.Free;
      raise;
    end;
  finally
    Copies.Free;
    Roots.Free;
    Originals.Free;
  end;
end;

end.
