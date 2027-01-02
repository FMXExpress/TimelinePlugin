unit MotionSceneEditor;

interface

uses System.Classes;

function EditMotionScenes(Labels: TStrings; Duration,Frame: Integer;
  out First,Last: Integer): Boolean;

implementation

uses
  System.SysUtils, System.UITypes, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Vcl.Dialogs, MotionScenes;

type
  TSceneWindow = class(TForm)
  private
    Draft: TStrings;
    Rows: TArray<TMotionScene>;
    List: TListBox;
    EditButton, DeleteButton: TButton;
    LengthFrames, Playhead, RangeFirst, RangeLast: Integer;
    procedure Setup(Data: TStrings; Duration,Frame: Integer);
    procedure Reload(Index: Integer);
    procedure ActionClick(Sender: TObject);
    procedure Accept(Sender: TObject);
  end;

procedure TSceneWindow.Reload(Index: Integer);
var
  I,Selected: Integer;
begin
  Rows := MotionSceneList(Draft,LengthFrames);
  Selected := -1;
  List.Items.BeginUpdate;
  try
    List.Clear;
    for I := 0 to High(Rows) do
    begin
      List.Items.Add(Format('  %d - %d      %s',[Rows[I].First+1,Rows[I].Last+1,Rows[I].Title]));
      if (Rows[I].LabelIndex=Index) or ((Index<0) and (Rows[I].First<=Playhead)) then
        Selected := I;
    end;
    if (Selected<0) and (Length(Rows)>0) then Selected := 0;
    List.ItemIndex := Selected;
  finally
    List.Items.EndUpdate;
  end;
  EditButton.Enabled := Selected>=0;
  DeleteButton.Enabled := Selected>=0;
end;

procedure TSceneWindow.ActionClick(Sender: TObject);
var
  ID,I,Index,F: Integer;
  Fields: TArray<string>;
begin
  ID := TButton(Sender).Tag;
  I := List.ItemIndex;
  Index := -1;
  Fields := TArray<string>.Create('',IntToStr(Playhead+1));
  if ID<>1 then
  begin
    if I<0 then Exit;
    Index := Rows[I].LabelIndex;
    if ID=3 then
    begin
      Draft.Delete(Index);
      Reload(-1);
      Exit;
    end;
    Fields[0] := Rows[I].Title;
    Fields[1] := IntToStr(Rows[I].First+1);
  end;
  while InputQuery('Scene marker',['Scene name','First frame'],Fields) do
  begin
    try
      if not TryStrToInt(Trim(Fields[1]),F) or (F<1) or (F>LengthFrames) then
        raise ERangeError.CreateFmt('Choose a start frame between 1 and %d.',[LengthFrames]);
      Index := StoreMotionScene(Draft,LengthFrames,Index,Fields[0],F-1);
    except
      on E: EArgumentException do
      begin
        MessageDlg(E.Message,mtError,[mbOK],0);
        Continue;
      end;
      on E: ERangeError do
      begin
        MessageDlg(E.Message,mtError,[mbOK],0);
        Continue;
      end;
    end;
    Reload(Index);
    Exit;
  end;
end;

procedure TSceneWindow.Accept(Sender: TObject);
var
  I: Integer;
begin
  I := List.ItemIndex;
  RangeFirst := 0;
  RangeLast := LengthFrames-1;
  if I>=0 then
    if not TryMotionScene(Draft,LengthFrames,Rows[I].Title,RangeFirst,RangeLast) then
    begin
      MessageDlg('Give the selected scene a unique name and start frame.',mtError,[mbOK],0);
      Exit;
    end;
  ModalResult := mrOk;
end;

procedure TSceneWindow.Setup(Data: TStrings; Duration,Frame: Integer);
var
  L: TLabel;
  B: TButton;
  function AddButton(const ID,Title: string; X,W,TagValue: Integer): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Name := ID;
    Result.Parent := Self;
    Result.SetBounds(X,316,W,30);
    Result.Caption := Title;
    Result.Tag := TagValue;
    Result.OnClick := ActionClick;
  end;
begin
  Draft := Data;
  LengthFrames := Duration;
  Playhead := Frame;
  Caption := 'Timeline scenes';
  Position := poMainFormCenter;
  BorderStyle := bsDialog;
  ClientWidth := 552;
  ClientHeight := 362;
  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(16,14,520,22);
  L.Caption := 'Each scene runs to the next marker. Apply selects the scene for loop playback.';
  List := TListBox.Create(Self);
  List.Name := 'SceneList';
  List.Parent := Self;
  List.SetBounds(16,42,520,260);
  List.OnDblClick := Accept;
  AddButton('SceneNew','New...',16,72,1);
  EditButton := AddButton('SceneEdit','Edit...',96,72,2);
  DeleteButton := AddButton('SceneDelete','Delete',176,72,3);
  B := AddButton('SceneCancel','Cancel',350,84,0);
  B.OnClick := nil;
  B.Cancel := True;
  B.ModalResult := mrCancel;
  B := AddButton('SceneApply','Apply',442,94,0);
  B.Default := True;
  B.OnClick := Accept;
  Reload(-1);
end;

function EditMotionScenes(Labels: TStrings; Duration,Frame: Integer;
  out First,Last: Integer): Boolean;
var
  Window: TSceneWindow;
  CopyLabels: TStringList;
begin
  Result := False;
  First := -1;
  Last := -1;
  if (Labels=nil) or (Duration<=0) then Exit;
  CopyLabels := TStringList.Create;
  try
    CopyLabels.Assign(Labels);
    Window := TSceneWindow.CreateNew(nil);
    try
      Window.Setup(CopyLabels,Duration,Frame);
      if Window.ShowModal<>mrOk then Exit;
      First := Window.RangeFirst;
      Last := Window.RangeLast;
      Labels.Assign(CopyLabels);
      Result := True;
    finally
      Window.Free;
    end;
  finally
    CopyLabels.Free;
  end;
end;

end.
