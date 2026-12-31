unit MotionRegistration;

interface

procedure Register;

implementation

uses
  System.Classes, DesignIntf, DesignEditors, MotionTimeline, MotionEditor;

type
  TMotionComponentEditor = class(TComponentEditor)
    procedure Edit; override;
    function GetVerbCount: Integer; override;
    function GetVerb(Index: Integer): string; override;
    procedure ExecuteVerb(Index: Integer); override;
  end;

procedure TMotionComponentEditor.Edit;
begin
  if EditMotionTimeline(Component as TMotionTimeline) then Designer.Modified;
end;

function TMotionComponentEditor.GetVerbCount: Integer;
begin
  Result := 1;
end;

function TMotionComponentEditor.GetVerb(Index: Integer): string;
begin
  Result := 'Edit motion timeline...';
end;

procedure TMotionComponentEditor.ExecuteVerb(Index: Integer);
begin
  Edit;
end;

procedure Register;
begin
  RegisterComponents('xComponent', [TMotionTimeline]);
  RegisterComponentEditor(TMotionTimeline, TMotionComponentEditor);
end;

end.
