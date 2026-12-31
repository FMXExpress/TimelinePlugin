unit MotionDock;

interface

uses
  DesignIntf, MotionTimeline;

procedure OpenMotionDock(Line: TMotionTimeline; const Designer: IDesigner);
function AllowMotionModal(Line: TMotionTimeline): Boolean;

implementation

uses
  System.Classes, System.SysUtils, System.UITypes, Vcl.Controls, Vcl.Forms, Vcl.Dialogs,
  DockForm, DeskUtil, DockableBaseTimeLineForm, MotionEditor;

const
  DockName = 'FMXMotionTimelineDock';

type
  // Reuse the plugin's VCL dock form resource. The legacy FMX container
  // stays unbound here. The motion panel is itself a VCL child.
  TMotionDockForm = class(TDockableBaseTimeLineForm)
  private
    FHost: TScrollBox;
    FPanel: TForm;
    FLine: TMotionTimeline;
    FDesigner: IDesigner;
    FWatched: TList;
    procedure Watch(C: TComponent);
    procedure Applied(Sender: TObject);
    procedure FitPanel(Sender: TObject);
    procedure Detach;
    function CanDiscard: Boolean;
    procedure Attach(Line: TMotionTimeline; const Designer: IDesigner);
    procedure Reveal;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure DoClose(var Action: TCloseAction); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

  TMotionNotifications = class(TInterfacedObject, IDesignNotification)
  public
    procedure ItemDeleted(const ADesigner: IDesigner; AItem: TPersistent);
    procedure ItemInserted(const ADesigner: IDesigner; AItem: TPersistent);
    procedure ItemsModified(const ADesigner: IDesigner);
    procedure SelectionChanged(const ADesigner: IDesigner; const ASelection: IDesignerSelections);
    procedure DesignerOpened(const ADesigner: IDesigner; AResurrecting: Boolean);
    procedure DesignerClosed(const ADesigner: IDesigner; AGoingDormant: Boolean);
  end;

var
  MotionHost: TMotionDockForm;
  Listener: IDesignNotification;
  RegisteredField: Boolean;

constructor TMotionDockForm.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnEndDock := nil;
  Name := DockName;
  DeskSection := DockName;
  Caption := 'Motion timeline';
  ClientWidth := 1020;
  ClientHeight := 630;
  FWatched := TList.Create;
  FHost := TScrollBox.Create(Self);
  FHost.Parent := Self;
  FHost.Align := alClient;
  FHost.AutoScroll := True;
  FHost.OnResize := FitPanel;
end;

destructor TMotionDockForm.Destroy;
begin
  if MotionHost = Self then MotionHost := nil;
  Detach;
  FreeAndNil(FWatched);
  inherited;
end;

procedure TMotionDockForm.Watch(C: TComponent);
begin
  if (C = nil) or (FWatched.IndexOf(C) >= 0) then Exit;
  C.FreeNotification(Self);
  FWatched.Add(C);
end;

procedure TMotionDockForm.Detach;
var
  C: TComponent;
begin
  FLine := nil;
  FDesigner := nil;
  FreeAndNil(FPanel);
  if Assigned(FWatched) then
    while FWatched.Count > 0 do
    begin
      C := TComponent(FWatched.Last);
      FWatched.Delete(FWatched.Count - 1);
      C.RemoveFreeNotification(Self);
    end;
end;

procedure TMotionDockForm.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and Assigned(FWatched) and
     (FWatched.Remove(AComponent) >= 0) then
  begin
    Detach;
    if not (csDestroying in ComponentState) then Hide;
  end;
end;

function TMotionDockForm.CanDiscard: Boolean;
begin
  Result := (FPanel = nil) or not MotionPanelDirty(FPanel);
  if not Result then
    Result := MessageDlg('Discard the unapplied changes to ' + FLine.Name +
      '? Choose Cancel to return to the draft and apply it first.',
      mtConfirmation, [mbYes,mbCancel], 0) = mrYes;
end;

procedure TMotionDockForm.DoClose(var Action: TCloseAction);
begin
  if not CanDiscard then
  begin
    Action := caNone;
    Exit;
  end;
  inherited;
  if Action <> caNone then
  begin
    Action := caHide;
    Detach;
  end;
end;

procedure TMotionDockForm.Applied(Sender: TObject);
begin
  if Assigned(FDesigner) and Assigned(FLine) then FDesigner.Modified;
end;

procedure TMotionDockForm.FitPanel(Sender: TObject);
begin
  if FPanel = nil then Exit;
  FPanel.Width := FHost.ClientWidth;
  FPanel.Height := FHost.ClientHeight;
end;

procedure TMotionDockForm.Attach(Line: TMotionTimeline; const Designer: IDesigner);
begin
  if (Line = FLine) and (Designer = FDesigner) then Exit;
  if not CanDiscard then Exit;
  Detach;
  try
    FLine := Line;
    FDesigner := Designer;
    Watch(Line);
    Watch(Line.Owner);
    // The panel detaches deleted controls from its draft and undo history.
    FPanel := CreateMotionPanel(FHost, Line, Applied);
    FPanel.Align := alNone;
    FPanel.Constraints.MinWidth := 985;
    FPanel.Constraints.MinHeight := 490;
    FPanel.SetBounds(0,0,FHost.ClientWidth,FHost.ClientHeight);
    FPanel.Show;
    Caption := 'Motion timeline - ' + Line.Owner.Name + '.' + Line.Name;
  except
    Detach;
    raise;
  end;
end;

procedure TMotionDockForm.Reveal;
begin
  if Floating then
  begin
    Show;
    BringToFront;
  end
  else
  begin
    ForceShow;
    FocusWindow(Self);
  end;
end;

procedure TMotionNotifications.ItemDeleted(const ADesigner: IDesigner; AItem: TPersistent);
begin
  if Assigned(MotionHost) and (AItem is TComponent) and
     (MotionHost.FWatched.IndexOf(AItem) >= 0) then
  begin
    MotionHost.Detach;
    MotionHost.Hide;
  end;
end;

procedure TMotionNotifications.DesignerClosed(const ADesigner: IDesigner; AGoingDormant: Boolean);
begin
  if Assigned(MotionHost) and (ADesigner = MotionHost.FDesigner) then
  begin
    MotionHost.Detach;
    MotionHost.Hide;
  end;
end;

procedure TMotionNotifications.ItemInserted(const ADesigner: IDesigner; AItem: TPersistent);
begin
end;

procedure TMotionNotifications.ItemsModified(const ADesigner: IDesigner);
begin
end;

procedure TMotionNotifications.SelectionChanged(const ADesigner: IDesigner;
  const ASelection: IDesignerSelections);
begin
  if Assigned(MotionHost) and Assigned(MotionHost.FPanel) and
    (ADesigner = MotionHost.FDesigner) and Assigned(ASelection) and
    (ASelection.Count = 1) and (ASelection.Items[0] is TMotionTarget) then
    SelectMotionTarget(MotionHost.FPanel, TMotionTarget(ASelection.Items[0]));
end;

procedure TMotionNotifications.DesignerOpened(const ADesigner: IDesigner;
  AResurrecting: Boolean);
begin
end;

function AllowMotionModal(Line: TMotionTimeline): Boolean;
begin
  Result := True;
  if not Assigned(MotionHost) or (MotionHost.FLine <> Line) then Exit;
  Result := MotionHost.CanDiscard;
  if Result then
  begin
    MotionHost.Detach;
    MotionHost.Hide;
  end
  else MotionHost.Reveal;
end;

procedure OpenMotionDock(Line: TMotionTimeline; const Designer: IDesigner);
begin
  if (Line = nil) or (Line.Owner = nil) or (Designer = nil) then Exit;
  if not Assigned(MotionHost) then MotionHost := TMotionDockForm.Create(nil);
  if Listener = nil then
  begin
    Listener := TMotionNotifications.Create;
    RegisterDesignNotification(Listener);
    if @RegisterFieldAddress <> nil then
    begin
      RegisterFieldAddress(DockName, @MotionHost);
      RegisteredField := True;
    end;
    RegisterDesktopFormClass(TMotionDockForm, DockName, DockName);
  end;
  MotionHost.Attach(Line, Designer);
  MotionHost.Reveal;
end;

initialization
  MotionHost := nil;
finalization
  if Assigned(Listener) then
  begin
    UnregisterDesignNotification(Listener);
    Listener := nil;
  end;
  if RegisteredField and (@UnregisterFieldAddress <> nil) then
    UnregisterFieldAddress(@MotionHost);
  FreeAndNil(MotionHost);
end.
