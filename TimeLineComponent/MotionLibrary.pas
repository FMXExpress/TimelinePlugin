unit MotionLibrary;

interface

function ChooseMotionClip(out FileName: string): Boolean;
function NewMotionClip(out FileName: string): Boolean;

implementation

uses
  System.Classes, System.SysUtils, System.IOUtils, System.UITypes,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.Dialogs;

const
  ClipExtension = '.motionclip';

type
  TClipBrowser = class(TForm)
  private
    FFolder: string;
    FolderPath, Selection: TEdit;
    Clips: TListBox;
    Choose: TButton;
    procedure Setup;
    procedure ListFolder(const Folder: string);
    procedure BrowseClick(Sender: TObject);
    procedure HomeClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure SelectionChanged(Sender: TObject);
    procedure ChooseClick(Sender: TObject);
  end;

var
  LastFolder: string;

function HomeFolder: string;
begin
  Result := TPath.Combine(TPath.Combine(TPath.GetDocumentsPath,
    'TimelinePlugin'), 'Clips');
  if not DirectoryExists(Result) then TDirectory.CreateDirectory(Result);
end;

function InitialFolder: string;
begin
  if (LastFolder <> '') and DirectoryExists(LastFolder) then
    Result := LastFolder
  else
    Result := HomeFolder;
end;

procedure TClipBrowser.Setup;
var
  CancelButton: TButton;
  function AddButton(X, Y, W: Integer; const Text: string;
    Handler: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := Self;
    Result.SetBounds(X,Y,W,28);
    Result.Caption := Text;
    Result.OnClick := Handler;
  end;
  function ReadOnlyField(Y: Integer): TEdit;
  begin
    Result := TEdit.Create(Self);
    Result.Parent := Self;
    Result.ReadOnly := True;
    Result.SetBounds(16,Y,528,24);
    Result.TabStop := False;
  end;
begin
  Caption := 'Motion clip library';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  ClientWidth := 560;
  ClientHeight := 444;
  FolderPath := ReadOnlyField(16);
  AddButton(16,48,114,'My clips',HomeClick);
  AddButton(138,48,126,'Other folder...',BrowseClick);
  AddButton(452,48,92,'Refresh',RefreshClick);
  Clips := TListBox.Create(Self);
  Clips.Parent := Self;
  Clips.SetBounds(16,86,528,260);
  Clips.Sorted := True;
  Clips.OnClick := SelectionChanged;
  Clips.OnDblClick := ChooseClick;
  Selection := ReadOnlyField(356);
  Choose := AddButton(336,400,100,'Use clip',ChooseClick);
  Choose.Default := True;
  CancelButton := AddButton(444,400,100,'Cancel',nil);
  CancelButton.ModalResult := mrCancel;
  CancelButton.Cancel := True;
  ListFolder(InitialFolder);
  ActiveControl := Clips;
end;

procedure TClipBrowser.ListFolder(const Folder: string);
var
  Files: TArray<string>;
  Path, Previous: string;
  I: Integer;
begin
  // Resolve the listing before changing the current folder, so a missing
  // network drive or unreadable directory leaves the previous list intact.
  Files := TDirectory.GetFiles(Folder, '*' + ClipExtension);
  Previous := '';
  if SameFileName(FFolder,Folder) and (Clips.ItemIndex >= 0) then
    Previous := Clips.Items[Clips.ItemIndex];
  FFolder := Folder;
  FolderPath.Text := Folder;
  FolderPath.SelStart := Length(Folder);
  FolderPath.Hint := Folder;
  FolderPath.ShowHint := True;
  Clips.Items.BeginUpdate;
  try
    Clips.Clear;
    for Path in Files do
      if SameText(ExtractFileExt(Path),ClipExtension) then
        Clips.Items.Add(ExtractFileName(Path));
    I := Clips.Items.IndexOf(Previous);
    if (I < 0) and (Clips.Items.Count > 0) then I := 0;
    Clips.ItemIndex := I;
  finally
    Clips.Items.EndUpdate;
  end;
  SelectionChanged(nil);
end;

procedure TClipBrowser.SelectionChanged(Sender: TObject);
begin
  Choose.Enabled := Clips.ItemIndex >= 0;
  if Choose.Enabled then Selection.Text := Clips.Items[Clips.ItemIndex]
  else Selection.Text := 'No .motionclip files here. Choose another folder or save a clip.';
end;

procedure TClipBrowser.BrowseClick(Sender: TObject);
var
  Dialog: TFileOpenDialog;
begin
  Dialog := TFileOpenDialog.Create(Self);
  try
    Dialog.Title := 'Choose a motion clip folder';
    Dialog.DefaultFolder := FFolder;
    Dialog.Options := [fdoPickFolders,fdoPathMustExist,fdoForceFileSystem,
      fdoNoChangeDir];
    if Dialog.Execute then ListFolder(Dialog.FileName);
  finally
    Dialog.Free;
  end;
end;

procedure TClipBrowser.HomeClick(Sender: TObject);
begin
  ListFolder(HomeFolder);
end;

procedure TClipBrowser.RefreshClick(Sender: TObject);
begin
  if DirectoryExists(FFolder) then ListFolder(FFolder)
  else ListFolder(HomeFolder);
end;

procedure TClipBrowser.ChooseClick(Sender: TObject);
begin
  if Clips.ItemIndex < 0 then Exit;
  if not FileExists(TPath.Combine(FFolder,Clips.Items[Clips.ItemIndex])) then
  begin
    RefreshClick(nil);
    MessageDlg('This clip is no longer available. Choose another clip.',
      mtInformation,[mbOK],0);
    Exit;
  end;
  ModalResult := mrOk;
end;

function ChooseMotionClip(out FileName: string): Boolean;
var
  Browser: TClipBrowser;
begin
  FileName := '';
  Browser := TClipBrowser.CreateNew(nil);
  try
    Browser.Setup;
    Result := Browser.ShowModal = mrOk;
    if Result then
    begin
      LastFolder := Browser.FFolder;
      FileName := TPath.Combine(LastFolder,Browser.Clips.Items[Browser.Clips.ItemIndex]);
    end;
  finally
    Browser.Free;
  end;
end;

function NewMotionClip(out FileName: string): Boolean;
var
  Dialog: TSaveDialog;
begin
  FileName := '';
  Result := False;
  Dialog := TSaveDialog.Create(nil);
  try
    Dialog.Title := 'Save motion clip';
    Dialog.InitialDir := InitialFolder;
    Dialog.Filter := 'Motion clips (*.motionclip)|*.motionclip';
    Dialog.DefaultExt := 'motionclip';
    Dialog.Options := [ofOverwritePrompt,ofPathMustExist,ofNoChangeDir,ofEnableSizing];
    while Dialog.Execute do
    begin
      // Validate the exact name checked by the native overwrite prompt.
      if not SameText(ExtractFileExt(Dialog.FileName),ClipExtension) then
      begin
        MessageDlg('Use the .motionclip extension.',mtInformation,[mbOK],0);
        Continue;
      end;
      FileName := Dialog.FileName;
      LastFolder := ExtractFileDir(FileName);
      Exit(True);
    end;
  finally
    Dialog.Free;
  end;
end;

end.
