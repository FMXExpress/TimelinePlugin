unit MotionTimeline;

interface

uses
  System.Classes, System.Generics.Collections, System.Math, System.SysUtils, System.Diagnostics, FMX.Types, FMX.Controls,
  MotionCore, MotionProperties, MotionShapes;

type
  TMotionTimeline = class;
  TMotionChildMode = (mcLoop, mcOnce, mcFixed);
  TMotionTarget = FMX.Controls.TControl;

  TMotionTrack = class(TCollectionItem)
  private
    FChannel: TMotionChannel;
    FProperties: TMotionProperties;
    FPropertyKeys, FMorph, FOriginalPath: string;
    FTween: TMotionPolygonTween;
    FPathApplied: Boolean;
    FTarget: TControl;
    FSourceTimeline: TMotionTimeline;
    FSourceTrackName: string;
    FTrackName, FFolder: string;
    FLocked, FHidden, FMask, FGuide: Boolean;
    FAppliedMask, FAppliedGuide, FSavedClip, FSavedVisible: Boolean;
    FOverridePivot, FAppliedPivot: Boolean;
    FPivotX, FPivotY, FSavedPivotX, FSavedPivotY: Single;
    function MotionSource: TMotionTrack;
    procedure SetPropertyKeys(const Value: string);
    procedure SetMorph(const Value: string);
    procedure RestorePath;
    procedure RestorePivot;
    procedure SetOverridePivot(Value: Boolean);
    procedure SetPivotX(Value: Single);
    procedure SetPivotY(Value: Single);
    procedure RestoreLayer;
    procedure SetMask(Value: Boolean);
    procedure SetGuide(Value: Boolean);
    procedure SetTrackName(const Value: string);
    procedure SetTarget(Value: TControl);
    procedure SetSourceTimeline(Value: TMotionTimeline);
  protected
    procedure DefineProperties(Filer: TFiler); override;
    function GetDisplayName: string; override;
  public
    constructor Create(Collection: TCollection); override;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
    function SamplePose(Frame: Integer): TMotionPose;
    function PolygonPath(Frame: Integer): string;
    function IsPath: Boolean;
    function Capture: TMotionPose;
    function EffectiveChannel: TMotionChannel;
    function EffectivePropertyKeys: string;
    function EffectivePivotX: Single;
    function EffectivePivotY: Single;
    procedure Apply(Frame: Integer);
    property Channel: TMotionChannel read FChannel;
  published
    property SourceTimeline: TMotionTimeline read FSourceTimeline write SetSourceTimeline;
    property SourceTrackName: string read FSourceTrackName write FSourceTrackName;
    property Target: TControl read FTarget write SetTarget;
    property Folder: string read FFolder write FFolder;
    property PropertyKeys: string read FPropertyKeys write SetPropertyKeys;
    property Morph: string read FMorph write SetMorph;
    property TrackName: string read FTrackName write SetTrackName;
    property OverridePivot: Boolean read FOverridePivot write SetOverridePivot default False;
    property PivotX: Single read FPivotX write SetPivotX;
    property PivotY: Single read FPivotY write SetPivotY;
    property Guide: Boolean read FGuide write SetGuide default False;
    property Mask: Boolean read FMask write SetMask default False;
    property Locked: Boolean read FLocked write FLocked default False;
    property Hidden: Boolean read FHidden write FHidden default False;
  end;

  TMotionTracks = class(TOwnedCollection)
  private
    FNames: TDictionary<string, TMotionTrack>;
    function NamedTrack(const Name: string): TMotionTrack;
    function Track(Index: Integer): TMotionTrack;
  protected
    procedure Notify(Item: TCollectionItem; Action: TCollectionNotification); override;
  public
    constructor Create(AOwner: TPersistent);
    destructor Destroy; override;
    function Bind(Control: TControl): TMotionTrack;
    property Items[Index: Integer]: TMotionTrack read Track; default;
  end;

  TMotionTimeline = class(TComponent)
  private
    FChildren: TList<TMotionTimeline>;
    FSourceUsers: TList<TMotionTrack>;
    FParentTimeline: TMotionTimeline;
    FParentStart, FFixedFrame: Integer;
    FChildMode: TMotionChildMode;
    FTracks: TMotionTracks;
    FFrameLabels: TStrings;
    FWave: TBytes;
    FWaveRevision: Integer;
    FPlayer: TObject;
    procedure ReadWave(S: TStream);
    procedure WriteWave(S: TStream);
    procedure SyncWave(Frame: Integer);
  private
    FTimer: TTimer;
    FClock: TStopwatch;
    FFrame, FStart, FFPS, FLength: Integer;
    FLoop, FAutoPlay: Boolean;
    FOnFrame: TNotifyEvent;
    procedure SetParentTimeline(Value: TMotionTimeline);
    procedure SetParentStart(Value: Integer);
    procedure SetChildMode(Value: TMotionChildMode);
    procedure SetFixedFrame(Value: Integer);
    procedure FollowParent(Notify: Boolean);
    procedure ApplyFrame(Frame: Integer; Notify: Boolean);
    procedure SetTracks(Value: TMotionTracks);
    procedure SetFrameLabels(Value: TStrings);
    function RequireLabel(const AName: string): Integer;
    function GetPlaying: Boolean;
    procedure SetFPS(Value: Integer);
    procedure SetLengthFrames(Value: Integer);
    procedure Tick(Sender: TObject);
    procedure RestartClock;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
    procedure DefineProperties(Filer: TFiler); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function ChildCount: Integer;
    function ChildAt(Index: Integer): TMotionTimeline;
    function MapParentFrame(Frame: Integer): Integer;
    procedure SetWave(const Data: TBytes);
    function WaveBytes: TBytes;
    property WaveRevision: Integer read FWaveRevision;
    procedure Seek(Frame: Integer);
    function TryGetLabelFrame(const AName: string; out Frame: Integer): Boolean;
    procedure GotoAndPlay(Frame: Integer); overload;
    procedure GotoAndPlay(const AName: string); overload;
    procedure GotoAndStop(Frame: Integer); overload;
    procedure GotoAndStop(const AName: string); overload;
    procedure Play;
    procedure Stop;
    property CurrentFrame: Integer read FFrame;
    property Playing: Boolean read GetPlaying;
  published
    property ParentTimeline: TMotionTimeline read FParentTimeline write SetParentTimeline;
    property ParentStart: Integer read FParentStart write SetParentStart default 0;
    property ChildMode: TMotionChildMode read FChildMode write SetChildMode default mcLoop;
    property FixedFrame: Integer read FFixedFrame write SetFixedFrame default 0;
    property Tracks: TMotionTracks read FTracks write SetTracks;
    // Each entry uses Name=Frame, with the same zero-based numbering as Seek.
    property FrameLabels: TStrings read FFrameLabels write SetFrameLabels;
    property FrameCount: Integer read FLength write SetLengthFrames default 120;
    property FPS: Integer read FFPS write SetFPS default 24;
    property Loop: Boolean read FLoop write FLoop default True;
    property AutoPlay: Boolean read FAutoPlay write FAutoPlay default False;
    property OnFrame: TNotifyEvent read FOnFrame write FOnFrame;
  end;

implementation

uses FMX.Objects{$IFDEF MSWINDOWS}, MotionAudio{$ENDIF};

type
  TTransformAccess = class(TControl);

constructor TMotionTrack.Create(Collection: TCollection);
begin
  inherited;
  FPivotX := 0.5;
  FPivotY := 0.5;
  FChannel := TMotionChannel.Create;
end;

destructor TMotionTrack.Destroy;
begin
  RestoreLayer;
  if Assigned(FSourceTimeline) then FSourceTimeline.FSourceUsers.Remove(Self);
  FProperties.Free;
  FChannel.Free;
  inherited;
end;

procedure TMotionTrack.DefineProperties(Filer: TFiler);
begin
  inherited;
  Filer.DefineProperty('MotionKeys', FChannel.ReadKeys, FChannel.WriteKeys, True);
end;

procedure TMotionTrack.Assign(Source: TPersistent);
begin
  if Source is TMotionTrack then
  begin
    if Source = Self then Exit;
    SourceTimeline := TMotionTrack(Source).SourceTimeline;
    SourceTrackName := TMotionTrack(Source).SourceTrackName;
    PropertyKeys := TMotionTrack(Source).PropertyKeys;
    Morph := TMotionTrack(Source).Morph;
    Folder := TMotionTrack(Source).Folder;
    TrackName := TMotionTrack(Source).TrackName;
    Locked := TMotionTrack(Source).Locked;
    Hidden := TMotionTrack(Source).Hidden;
    PivotX := TMotionTrack(Source).PivotX;
    PivotY := TMotionTrack(Source).PivotY;
    OverridePivot := TMotionTrack(Source).OverridePivot;
    Guide := TMotionTrack(Source).Guide;
    Mask := TMotionTrack(Source).Mask;
    Target := TMotionTrack(Source).Target;
    FChannel.Assign(TMotionTrack(Source).Channel);
  end
  else inherited;
end;

function TMotionTrack.GetDisplayName: string;
begin
  Result := Trim(FTrackName);
  if (Result = '') and Assigned(FTarget) then Result := FTarget.Name;
  if Result = '' then Result := inherited;
end;

function TMotionTrack.EffectivePivotX: Single;
begin
  if FOverridePivot then Exit(FPivotX);
  if FTarget = nil then Exit(0.5);
  Result := TTransformAccess(FTarget).RotationCenter.X;
end;

function TMotionTrack.EffectivePivotY: Single;
begin
  if FOverridePivot then Exit(FPivotY);
  if FTarget = nil then Exit(0.5);
  Result := TTransformAccess(FTarget).RotationCenter.Y;
end;

procedure TMotionTrack.RestorePivot;
begin
  if not FAppliedPivot then Exit;
  FAppliedPivot := False;
  if (FTarget = nil) or (csDestroying in FTarget.ComponentState) then Exit;
  TTransformAccess(FTarget).RotationCenter.X := FSavedPivotX;
  TTransformAccess(FTarget).RotationCenter.Y := FSavedPivotY;
end;

procedure TMotionTrack.SetOverridePivot(Value: Boolean);
begin
  if Value = FOverridePivot then Exit;
  if not Value then RestorePivot;
  FOverridePivot := Value;
  Changed(False);
end;

procedure TMotionTrack.SetPivotX(Value: Single);
begin
  if IsNan(Value) or (Value < 0) or (Value > 1) then
    raise ERangeError.Create('Pivot X must be between 0 and 1');
  if FPivotX = Value then Exit;
  FPivotX := Value;
  Changed(False);
end;

procedure TMotionTrack.SetPivotY(Value: Single);
begin
  if IsNan(Value) or (Value < 0) or (Value > 1) then
    raise ERangeError.Create('Pivot Y must be between 0 and 1');
  if FPivotY = Value then Exit;
  FPivotY := Value;
  Changed(False);
end;

procedure TMotionTrack.RestoreLayer;
begin
  RestorePath;
  RestorePivot;
  if (FAppliedMask or FAppliedGuide) and Assigned(FTarget) and
     not (csDestroying in FTarget.ComponentState) then
  begin
    if FAppliedMask then TTransformAccess(FTarget).ClipChildren := FSavedClip;
    if FAppliedGuide then FTarget.Visible := FSavedVisible;
  end;
  FAppliedMask := False;
  FAppliedGuide := False;
end;

procedure TMotionTrack.SetGuide(Value: Boolean);
begin
  if Value = FGuide then Exit;
  RestoreLayer;
  FGuide := Value;
  if Value then FMask := False;
  Changed(False);
end;

procedure TMotionTrack.SetMask(Value: Boolean);
begin
  if Value = FMask then Exit;
  RestoreLayer;
  FMask := Value;
  if Value then FGuide := False;
  Changed(False);
end;

procedure TMotionTrack.SetTrackName(const Value: string);
begin
  if FTrackName = Value then Exit;
  if Collection is TMotionTracks then FreeAndNil(TMotionTracks(Collection).FNames);
  FTrackName := Value;
  Changed(False);
end;

procedure TMotionTrack.SetTarget(Value: TControl);
var
  Owner: TPersistent;
begin
  if Value = FTarget then Exit;
  RestoreLayer;
  Owner := nil;
  if Assigned(Collection) then Owner := Collection.Owner;
  if Assigned(Value) and (Owner is TMotionTimeline) then
    Value.FreeNotification(TMotionTimeline(Owner));
  FTarget := Value;
  Changed(False);
end;

procedure TMotionTrack.SetSourceTimeline(Value: TMotionTimeline);
begin
  if Value = FSourceTimeline then Exit;
  // Collection items cannot receive TComponent.Notification. Track reverse
  // references explicitly, including temporary copies kept in undo history.
  if Assigned(Value) then
  begin
    if csDestroying in Value.ComponentState then
      raise EArgumentException.Create('Source timeline is being destroyed');
    Value.FSourceUsers.Add(Self);
  end;
  if Assigned(FSourceTimeline) then FSourceTimeline.FSourceUsers.Remove(Self);
  FSourceTimeline := Value;
  Changed(False);
end;

procedure TMotionTrack.SetPropertyKeys(const Value: string);
var
  Parsed: TMotionProperties;
begin
  if Value = FPropertyKeys then Exit;
  Parsed := nil;
  if Value <> '' then Parsed := TMotionProperties.Create(Value);
  FProperties.Free;
  FProperties := Parsed;
  FPropertyKeys := Value;
  Changed(False);
end;

function TMotionTrack.IsPath: Boolean;
begin
  Result := FTarget is FMX.Objects.TPath;
end;

procedure TMotionTrack.RestorePath;
begin
  if not FPathApplied then Exit;
  FPathApplied := False;
  if IsPath and not (csDestroying in FTarget.ComponentState) then
    FMX.Objects.TPath(FTarget).Data.Data := FOriginalPath;
  FOriginalPath := '';
end;

procedure TMotionTrack.SetMorph(const Value: string);
var
  Parts: TArray<string>;
  A,B: Integer;
begin
  if Value=FMorph then Exit;
  if Value<>'' then
  begin
    Parts := Value.Split(['|']);
    if Length(Parts)<>4 then raise EArgumentException.Create('Expected start|end|points|points');
    A := StrToInt(Parts[0]);
    B := StrToInt(Parts[1]);
    FTween := TMotionPolygonTween.Parse(Parts[2],Parts[3],A,B);
  end
  else RestorePath;
  FMorph := Value;
  Changed(False);
end;

function TMotionTrack.PolygonPath(Frame: Integer): string;
begin
  if FMorph='' then Exit('');
  Result := FTween.Path(Frame);
end;

function TMotionTrack.MotionSource: TMotionTrack;
var
  Match: TMotionTrack;
begin
  Result := Self;
  if FSourceTimeline = nil then Exit;
  Match := FSourceTimeline.Tracks.NamedTrack(FSourceTrackName);
  // Use the source's own keys directly. Links never recurse or take ownership.
  if Assigned(Match) and (Match <> Self) and (Match.Channel.Count > 0) then
    Result := Match;
end;

function TMotionTrack.EffectiveChannel: TMotionChannel;
begin
  Result := MotionSource.Channel;
end;

function TMotionTrack.EffectivePropertyKeys: string;
begin
  Result := MotionSource.PropertyKeys;
end;

function TMotionTrack.SamplePose(Frame: Integer): TMotionPose;
var
  Src: TMotionTrack;
begin
  Src := MotionSource;
  Result := Src.Channel.Sample(Frame);
  if Assigned(Src.FProperties) then Src.FProperties.Apply(Frame,Result);
end;

function TMotionTrack.Capture: TMotionPose;
begin
  Result := TMotionPose.AtXY(0, 0);
  if not Assigned(FTarget) then Exit;
  Result.X := FTarget.Position.X;
  Result.Y := FTarget.Position.Y;
  Result.ScaleX := TTransformAccess(FTarget).Scale.X;
  Result.ScaleY := TTransformAccess(FTarget).Scale.Y;
  Result.Angle := TTransformAccess(FTarget).RotationAngle;
  Result.Opacity := FTarget.Opacity;
  Result.Visible := FTarget.Visible;
end;

procedure TMotionTrack.Apply(Frame: Integer);
var
  P: TMotionPose;
  Samples: TMotionChannel;
begin
  if FTarget = nil then Exit;
  // The editor never calls Apply on its drafts. Change the live target
  // only during playback and restore its prior flags on unbind or mode change.
  if FGuide then
  begin
    if not FAppliedGuide then FSavedVisible := FTarget.Visible;
    FAppliedGuide := True;
    if FTarget.Visible then FTarget.Visible := False;
    Exit;
  end;
  if FMask then
  begin
    if not FAppliedMask then FSavedClip := TTransformAccess(FTarget).ClipChildren;
    FAppliedMask := True;
    if not TTransformAccess(FTarget).ClipChildren then
      TTransformAccess(FTarget).ClipChildren := True;
  end;
  Samples := EffectiveChannel;
  if Samples.Count = 0 then Exit;
  // Muting leaves the authored poses intact. Locked only affects editing.
  if FHidden then
  begin
    if FTarget.Visible then FTarget.Visible := False;
    Exit;
  end;
  P := SamplePose(Frame);
  if P.Visible then
  begin
    if (FMorph <> '') and IsPath then
    begin
      if not FPathApplied then FOriginalPath := FMX.Objects.TPath(FTarget).Data.Data;
      FPathApplied := True;
      FMX.Objects.TPath(FTarget).Data.Data := PolygonPath(Frame);
    end;
    if FOverridePivot then
    begin
      // Save once per binding. Draft copies never inherit the live backup.
      if not FAppliedPivot then
      begin
        FSavedPivotX := TTransformAccess(FTarget).RotationCenter.X;
        FSavedPivotY := TTransformAccess(FTarget).RotationCenter.Y;
        FAppliedPivot := True;
      end;
      if TTransformAccess(FTarget).RotationCenter.X <> FPivotX then
        TTransformAccess(FTarget).RotationCenter.X := FPivotX;
      if TTransformAccess(FTarget).RotationCenter.Y <> FPivotY then
        TTransformAccess(FTarget).RotationCenter.Y := FPivotY;
    end;
    if FTarget.Position.X <> P.X then FTarget.Position.X := P.X;
    if FTarget.Position.Y <> P.Y then FTarget.Position.Y := P.Y;
    if TTransformAccess(FTarget).Scale.X <> P.ScaleX then TTransformAccess(FTarget).Scale.X := P.ScaleX;
    if TTransformAccess(FTarget).Scale.Y <> P.ScaleY then TTransformAccess(FTarget).Scale.Y := P.ScaleY;
    if TTransformAccess(FTarget).RotationAngle <> P.Angle then TTransformAccess(FTarget).RotationAngle := P.Angle;
    if FTarget.Opacity <> P.Opacity then FTarget.Opacity := P.Opacity;
  end;
  if FTarget.Visible <> P.Visible then FTarget.Visible := P.Visible;
end;

constructor TMotionTracks.Create(AOwner: TPersistent);
begin
  inherited Create(AOwner, TMotionTrack);
end;

destructor TMotionTracks.Destroy;
begin
  FreeAndNil(FNames);
  inherited;
end;

procedure TMotionTracks.Notify(Item: TCollectionItem; Action: TCollectionNotification);
begin
  // Notify also runs inside BeginUpdate/EndUpdate. Never keep a pointer to
  // an extracted item, even when the collection's Update callback is deferred.
  FreeAndNil(FNames);
  inherited;
end;

function TMotionTracks.NamedTrack(const Name: string): TMotionTrack;
var
  I: Integer;
  Key: string;
  Index: TDictionary<string, TMotionTrack>;
begin
  Result := nil;
  if Trim(Name) = '' then Exit;
  if FNames = nil then
  begin
    Index := TDictionary<string, TMotionTrack>.Create;
    try
      for I := 0 to Count - 1 do
      begin
        Key := UpperCase(Trim(Items[I].TrackName));
        if Key = '' then Continue;
        // Nil marks an ambiguous name. Key data itself is never cached.
        if Index.ContainsKey(Key) then Index[Key] := nil
        else Index.Add(Key, Items[I]);
      end;
      FNames := Index;
    except
      Index.Free;
      raise;
    end;
  end;
  FNames.TryGetValue(UpperCase(Trim(Name)), Result);
end;

function TMotionTracks.Track(Index: Integer): TMotionTrack;
begin
  Result := TMotionTrack(inherited Items[Index]);
end;

function TMotionTracks.Bind(Control: TControl): TMotionTrack;
var
  I: Integer;
begin
  if Control = nil then raise EArgumentNilException.Create('Control');
  for I := 0 to Count - 1 do
    if Items[I].Target = Control then Exit(Items[I]);
  Result := TMotionTrack(Add);
  Result.Target := Control;
  Result.Channel.Put(0, Result.Capture, meHold);
end;

constructor TMotionTimeline.Create(AOwner: TComponent);
begin
  inherited;
  FChildren := TList<TMotionTimeline>.Create;
  FSourceUsers := TList<TMotionTrack>.Create;
  FTracks := TMotionTracks.Create(Self);
  FFrameLabels := TStringList.Create;
  FLength := 120;
  FFPS := 24;
  FLoop := True;
  FTimer := TTimer.Create(nil);
  FTimer.Enabled := False;
  FTimer.OnTimer := Tick;
end;

destructor TMotionTimeline.Destroy;
var
  UserTrack: TMotionTrack;
begin
  FreeAndNil(FTimer);
  FreeAndNil(FPlayer);
  // Edges are non-owning. Break both directions before base-class destruction,
  // including timelines with the same owner, which may receive no notifications.
  if Assigned(FParentTimeline) then FParentTimeline.FChildren.Remove(Self);
  FParentTimeline := nil;
  if Assigned(FChildren) then
  begin
    while FChildren.Count > 0 do
    begin
      FChildren.Last.FParentTimeline := nil;
      FChildren.Delete(FChildren.Count - 1);
    end;
    FreeAndNil(FChildren);
  end;
  if Assigned(FSourceUsers) then
  begin
    for UserTrack in FSourceUsers do UserTrack.FSourceTimeline := nil;
    FreeAndNil(FSourceUsers);
  end;
  FreeAndNil(FFrameLabels);
  FreeAndNil(FTracks);
  inherited;
end;

procedure TMotionTimeline.Notification(AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
begin
  inherited;
  if (Operation = opRemove) and Assigned(FTracks) then
    for I := 0 to FTracks.Count - 1 do
      if FTracks[I].Target = AComponent then FTracks[I].Target := nil;
end;

procedure TMotionTimeline.Loaded;
begin
  inherited;
  if csDesigning in ComponentState then Exit;
  if Assigned(FParentTimeline) then FollowParent(False)
  else if AutoPlay then Play else Seek(0);
end;

procedure TMotionTimeline.SetParentTimeline(Value: TMotionTimeline);
var
  Ancestor: TMotionTimeline;
begin
  if Value = FParentTimeline then Exit;
  Ancestor := Value;
  while Assigned(Ancestor) do
  begin
    if Ancestor = Self then raise EArgumentException.Create('Timeline cycle');
    if csDestroying in Ancestor.ComponentState then
      raise EArgumentException.Create('Parent timeline is being destroyed');
    Ancestor := Ancestor.ParentTimeline;
  end;
  if Assigned(Value) then Value.FChildren.Add(Self);
  if Assigned(FParentTimeline) then FParentTimeline.FChildren.Remove(Self);
  FParentTimeline := Value;
  Stop;
  FollowParent(False);
end;

procedure TMotionTimeline.SetParentStart(Value: Integer);
begin
  if (Value < 0) or (Value >= MaxMotionFrames) then
    raise ERangeError.Create('Invalid parent start');
  FParentStart := Value;
  FollowParent(False);
end;

procedure TMotionTimeline.SetChildMode(Value: TMotionChildMode);
begin
  FChildMode := Value;
  FollowParent(False);
end;

procedure TMotionTimeline.SetFixedFrame(Value: Integer);
begin
  if (Value < 0) or (Value >= MaxMotionFrames) then
    raise ERangeError.Create('Invalid fixed frame');
  FFixedFrame := Value;
  FollowParent(False);
end;

function TMotionTimeline.ChildCount: Integer;
begin
  Result := FChildren.Count;
end;

function TMotionTimeline.ChildAt(Index: Integer): TMotionTimeline;
begin
  Result := FChildren[Index];
end;

function TMotionTimeline.MapParentFrame(Frame: Integer): Integer;
begin
  if Frame < FParentStart then Exit(0);
  Result := Frame - FParentStart;
  case FChildMode of
    mcLoop: Result := Result mod FLength;
    mcFixed: Result := FFixedFrame;
  end;
  if Result >= FLength then Result := FLength - 1;
end;

procedure TMotionTimeline.FollowParent(Notify: Boolean);
begin
  if (FParentTimeline = nil) or
     ((ComponentState * [csLoading, csDestroying, csDesigning]) <> []) or
     ((FParentTimeline.ComponentState * [csLoading, csDestroying, csDesigning]) <> []) then Exit;
  ApplyFrame(MapParentFrame(FParentTimeline.CurrentFrame), Notify);
end;

procedure TMotionTimeline.ApplyFrame(Frame: Integer; Notify: Boolean);
var
  I: Integer;
  Child: TMotionTimeline;
  Changed: Boolean;
begin
  Changed := FFrame <> Frame;
  FFrame := Frame;
  for I := 0 to FTracks.Count - 1 do FTracks[I].Apply(Frame);
  I := 0;
  while I < FChildren.Count do
  begin
    Child := FChildren[I];
    Child.FollowParent(Notify);
    // A callback may detach the child during playback.
    if (I < FChildren.Count) and (FChildren[I] = Child) then Inc(I);
  end;
  if Notify and Changed and Assigned(FOnFrame) then FOnFrame(Self);
end;

procedure TMotionTimeline.SetTracks(Value: TMotionTracks);
begin
  if Value <> FTracks then FTracks.Assign(Value);
end;

procedure TMotionTimeline.SetFrameLabels(Value: TStrings);
begin
  if Value <> FFrameLabels then FFrameLabels.Assign(Value);
end;

function TMotionTimeline.TryGetLabelFrame(const AName: string; out Frame: Integer): Boolean;
var
  I, Candidate, Separator: Integer;
  Key, Entry: string;
begin
  Result := False;
  Frame := -1;
  Key := Trim(AName);
  if (Key = '') or (Pos('=', Key) <> 0) then Exit;
  Candidate := -1;
  // Resolve on demand so in-place Object Inspector edits and duration changes
  // cannot leave a stale lookup table. Playback ticks never scan this list.
  for I := 0 to FFrameLabels.Count - 1 do
  begin
    Entry := FFrameLabels[I];
    Separator := Pos('=', Entry);
    if Separator = 0 then Continue;
    if not SameText(Trim(Copy(Entry, 1, Separator - 1)), Key) then Continue;
    if Candidate >= 0 then Exit;
    if not TryStrToInt(Trim(Copy(Entry, Separator + 1, MaxInt)), Candidate) then Exit;
    if (Candidate < 0) or (Candidate >= FrameCount) then Exit;
  end;
  Frame := Candidate;
  Result := Frame >= 0;
end;

function TMotionTimeline.RequireLabel(const AName: string): Integer;
begin
  if not TryGetLabelFrame(AName, Result) then
    raise EArgumentException.CreateFmt('Unknown, ambiguous or invalid frame label "%s"', [AName]);
end;

function TMotionTimeline.GetPlaying: Boolean;
begin
  Result := FTimer.Enabled;
end;

procedure TMotionTimeline.SetFPS(Value: Integer);
begin
  if (Value < 1) or (Value > 240) then raise ERangeError.Create('FPS must be 1..240');
  FFPS := Value;
  if FTimer.Enabled then RestartClock;
end;

procedure TMotionTimeline.SetLengthFrames(Value: Integer);
begin
  if (Value < 1) or (Value > MaxMotionFrames) then
    raise ERangeError.Create('Invalid frame count');
  FLength := Value;
  if Assigned(FParentTimeline) then FollowParent(False)
  else if FFrame >= Value then Seek(Value - 1);
end;

procedure TMotionTimeline.DefineProperties(Filer: TFiler);
begin
  inherited;
  Filer.DefineBinaryProperty('MotionWave',ReadWave,WriteWave,Length(FWave)>0);
end;

procedure TMotionTimeline.ReadWave(S: TStream);
var
  Data: TBytes;
begin
  if (S.Size < 44) or (S.Size > 128*1024*1024+45) then
    raise EReadError.Create('Invalid embedded WAV size');
  SetLength(Data,S.Size);
  S.ReadBuffer(Data[0],Length(Data));
  SetWave(Data);
end;

procedure TMotionTimeline.WriteWave(S: TStream);
begin
  if Length(FWave)>0 then S.WriteBuffer(FWave[0],Length(FWave));
end;

function TMotionTimeline.WaveBytes: TBytes;
begin
  Result := Copy(FWave);
end;

procedure TMotionTimeline.SetWave(const Data: TBytes);
begin
  if (Length(Data) = Length(FWave)) and
     ((Length(Data) = 0) or CompareMem(@Data[0],@FWave[0],Length(Data))) then Exit;
  if Length(Data) > 128*1024*1024+45 then
    raise ERangeError.Create('Embedded WAV exceeds size limit');
  {$IFDEF MSWINDOWS}
  if Length(Data)>0 then TMotionAudio.FromBytes(Data).Free;
  {$ENDIF}
  FreeAndNil(FPlayer);
  FWave := Copy(Data);
  Inc(FWaveRevision);
  if FTimer.Enabled then SyncWave(FFrame);
end;

procedure TMotionTimeline.SyncWave(Frame: Integer);
begin
  {$IFDEF MSWINDOWS}
  if (Length(FWave)=0) or (FParentTimeline<>nil) or (csDesigning in ComponentState) then Exit;
  if FPlayer = nil then FPlayer := TMotionAudio.FromBytes(FWave);
  TMotionAudio(FPlayer).Sync(Frame,FFPS,True);
  {$ENDIF}
end;

procedure TMotionTimeline.RestartClock;
begin
  FStart := FFrame;
  FClock := TStopwatch.StartNew;
  FTimer.Interval := 500 div FFPS;
  SyncWave(FFrame);
end;

procedure TMotionTimeline.Seek(Frame: Integer);
begin
  if (Frame < 0) or (Frame >= FLength) then raise ERangeError.Create('Invalid frame');
  if csDesigning in ComponentState then Exit;
  ApplyFrame(Frame, False);
  if FTimer.Enabled then RestartClock;
end;

procedure TMotionTimeline.Play;
begin
  if Assigned(FParentTimeline) or (csDesigning in ComponentState) or FTimer.Enabled then Exit;
  GotoAndPlay(FFrame);
end;

procedure TMotionTimeline.GotoAndPlay(Frame: Integer);
begin
  Seek(Frame);
  if Assigned(FParentTimeline) or (csDesigning in ComponentState) or FTimer.Enabled then Exit;
  RestartClock;
  FTimer.Enabled := True;
end;

procedure TMotionTimeline.GotoAndPlay(const AName: string);
begin
  GotoAndPlay(RequireLabel(AName));
end;

procedure TMotionTimeline.GotoAndStop(Frame: Integer);
begin
  Seek(Frame);
  Stop;
end;

procedure TMotionTimeline.GotoAndStop(const AName: string);
begin
  GotoAndStop(RequireLabel(AName));
end;

procedure TMotionTimeline.Stop;
begin
  FTimer.Enabled := False;
  FreeAndNil(FPlayer);
end;

procedure TMotionTimeline.Tick(Sender: TObject);
var
  N: Int64;
begin
  if Assigned(FParentTimeline) or not FTimer.Enabled then Exit;
  N := FStart + (FClock.ElapsedMilliseconds * FFPS) div 1000;
  if not FLoop and (N >= FLength) then
  begin
    Stop;
    N := FLength - 1;
  end;
  N := N mod FLength;
  if FTimer.Enabled and (FLength = 1) then SyncWave(0);
  if N = FFrame then Exit;
  if FTimer.Enabled then SyncWave(Integer(N));
  ApplyFrame(Integer(N), True);
end;

initialization
  GroupDescendentsWith(TMotionTimeline, TFmxObject);
  RegisterClass(TMotionTimeline);
finalization
  UnRegisterClass(TMotionTimeline);
end.
