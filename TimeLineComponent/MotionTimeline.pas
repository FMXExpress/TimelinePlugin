unit MotionTimeline;

interface

uses
  System.Classes, System.SysUtils, System.Diagnostics, FMX.Types, FMX.Controls,
  MotionCore;

type
  TMotionTimeline = class;
  TMotionTarget = FMX.Controls.TControl;

  TMotionTrack = class(TCollectionItem)
  private
    FChannel: TMotionChannel;
    FTarget: TControl;
    procedure SetTarget(Value: TControl);
  protected
    procedure DefineProperties(Filer: TFiler); override;
    function GetDisplayName: string; override;
  public
    constructor Create(Collection: TCollection); override;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
    function Capture: TMotionPose;
    procedure Apply(Frame: Integer);
    property Channel: TMotionChannel read FChannel;
  published
    property Target: TControl read FTarget write SetTarget;
  end;

  TMotionTracks = class(TOwnedCollection)
  private
    function Track(Index: Integer): TMotionTrack;
  public
    constructor Create(AOwner: TPersistent);
    function Bind(Control: TControl): TMotionTrack;
    property Items[Index: Integer]: TMotionTrack read Track; default;
  end;

  TMotionTimeline = class(TComponent)
  private
    FTracks: TMotionTracks;
    FTimer: TTimer;
    FClock: TStopwatch;
    FFrame, FStart, FFPS, FLength: Integer;
    FLoop, FAutoPlay: Boolean;
    FOnFrame: TNotifyEvent;
    procedure SetTracks(Value: TMotionTracks);
    procedure SetFPS(Value: Integer);
    procedure SetLengthFrames(Value: Integer);
    procedure Tick(Sender: TObject);
    procedure RestartClock;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Seek(Frame: Integer);
    procedure Play;
    procedure Stop;
    property CurrentFrame: Integer read FFrame;
  published
    property Tracks: TMotionTracks read FTracks write SetTracks;
    property FrameCount: Integer read FLength write SetLengthFrames default 120;
    property FPS: Integer read FFPS write SetFPS default 24;
    property Loop: Boolean read FLoop write FLoop default True;
    property AutoPlay: Boolean read FAutoPlay write FAutoPlay default False;
    property OnFrame: TNotifyEvent read FOnFrame write FOnFrame;
  end;

implementation

constructor TMotionTrack.Create(Collection: TCollection);
begin
  inherited;
  FChannel := TMotionChannel.Create;
end;

destructor TMotionTrack.Destroy;
begin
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
    Target := TMotionTrack(Source).Target;
    FChannel.Assign(TMotionTrack(Source).Channel);
  end
  else inherited;
end;

function TMotionTrack.GetDisplayName: string;
begin
  if Assigned(FTarget) then Result := FTarget.Name else Result := inherited;
end;

procedure TMotionTrack.SetTarget(Value: TControl);
var
  Owner: TPersistent;
begin
  if Value = FTarget then Exit;
  Owner := Collection.Owner;
  if Assigned(Value) and (Owner is TMotionTimeline) then
    Value.FreeNotification(TMotionTimeline(Owner));
  FTarget := Value;
  Changed(False);
end;

function TMotionTrack.Capture: TMotionPose;
begin
  Result := TMotionPose.AtXY(0, 0);
  if not Assigned(FTarget) then Exit;
  Result.X := FTarget.Position.X;
  Result.Y := FTarget.Position.Y;
  Result.ScaleX := FTarget.Scale.X;
  Result.ScaleY := FTarget.Scale.Y;
  Result.Angle := FTarget.RotationAngle;
  Result.Opacity := FTarget.Opacity;
  Result.Visible := FTarget.Visible;
end;

procedure TMotionTrack.Apply(Frame: Integer);
var
  P: TMotionPose;
begin
  if (FTarget = nil) or (Channel.Count = 0) then Exit;
  P := Channel.Sample(Frame);
  if P.Visible then
  begin
    if FTarget.Position.X <> P.X then FTarget.Position.X := P.X;
    if FTarget.Position.Y <> P.Y then FTarget.Position.Y := P.Y;
    if FTarget.Scale.X <> P.ScaleX then FTarget.Scale.X := P.ScaleX;
    if FTarget.Scale.Y <> P.ScaleY then FTarget.Scale.Y := P.ScaleY;
    if FTarget.RotationAngle <> P.Angle then FTarget.RotationAngle := P.Angle;
    if FTarget.Opacity <> P.Opacity then FTarget.Opacity := P.Opacity;
  end;
  if FTarget.Visible <> P.Visible then FTarget.Visible := P.Visible;
end;

constructor TMotionTracks.Create(AOwner: TPersistent);
begin
  inherited Create(AOwner, TMotionTrack);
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
  FTracks := TMotionTracks.Create(Self);
  FLength := 120;
  FFPS := 24;
  FLoop := True;
  FTimer := TTimer.Create(nil);
  FTimer.Enabled := False;
  FTimer.OnTimer := Tick;
end;

destructor TMotionTimeline.Destroy;
begin
  FreeAndNil(FTimer);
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
  if AutoPlay then Play else Seek(0);
end;

procedure TMotionTimeline.SetTracks(Value: TMotionTracks);
begin
  if Value <> FTracks then FTracks.Assign(Value);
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
  if FFrame >= Value then Seek(Value - 1);
end;

procedure TMotionTimeline.RestartClock;
begin
  FStart := FFrame;
  FClock := TStopwatch.StartNew;
  FTimer.Interval := 500 div FFPS;
end;

procedure TMotionTimeline.Seek(Frame: Integer);
var
  I: Integer;
begin
  if (Frame < 0) or (Frame >= FLength) then raise ERangeError.Create('Invalid frame');
  if csDesigning in ComponentState then Exit;
  FFrame := Frame;
  if FTimer.Enabled then RestartClock;
  for I := 0 to FTracks.Count - 1 do FTracks[I].Apply(Frame);
end;

procedure TMotionTimeline.Play;
begin
  if (csDesigning in ComponentState) or FTimer.Enabled then Exit;
  Seek(FFrame);
  RestartClock;
  FTimer.Enabled := True;
end;

procedure TMotionTimeline.Stop;
begin
  FTimer.Enabled := False;
end;

procedure TMotionTimeline.Tick(Sender: TObject);
var
  N: Int64;
  I: Integer;
begin
  N := FStart + (FClock.ElapsedMilliseconds * FFPS) div 1000;
  if not FLoop and (N >= FLength) then
  begin
    Stop;
    N := FLength - 1;
  end;
  N := N mod FLength;
  if N = FFrame then Exit;
  FFrame := Integer(N);
  for I := 0 to FTracks.Count - 1 do FTracks[I].Apply(FFrame);
  if Assigned(FOnFrame) then FOnFrame(Self);
end;

initialization
  GroupDescendentsWith(TMotionTimeline, TFmxObject);
  RegisterClass(TMotionTimeline);
finalization
  UnRegisterClass(TMotionTimeline);
end.
