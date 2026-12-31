unit MotionRegistration;

interface

procedure Register;

implementation

uses
  System.Classes, DesignIntf, DesignEditors, MotionTimeline, MotionEditor, MotionDock;

type
  TMotionComponentEditor = class(TComponentEditor)
    procedure Edit; override;
    function GetVerbCount: Integer; override;
    function GetVerb(Index: Integer): string; override;
    procedure ExecuteVerb(Index: Integer); override;
  end;

procedure TMotionComponentEditor.Edit;
begin
  OpenMotionDock(Component as TMotionTimeline, Designer);
end;

function TMotionComponentEditor.GetVerbCount: Integer;
begin
  Result := 2;
end;

function TMotionComponentEditor.GetVerb(Index: Integer): string;
begin
  if Index = 0 then Result := 'Show motion timeline'
  else Result := 'Edit motion timeline in dialog...';
end;

procedure TMotionComponentEditor.ExecuteVerb(Index: Integer);
begin
  if Index = 0 then Edit
  else if AllowMotionModal(Component as TMotionTimeline) then
    if EditMotionTimeline(Component as TMotionTimeline) then Designer.Modified;
end;

procedure Register;
begin
  RegisterComponents('xComponent', [TMotionTimeline]);
  RegisterComponentEditor(TMotionTimeline, TMotionComponentEditor);
end;

end.
