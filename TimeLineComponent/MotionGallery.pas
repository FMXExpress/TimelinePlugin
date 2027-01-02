unit MotionGallery;

interface

uses MotionTimeline;

function ChooseMotionSymbol(Source: TMotionTimeline): TMotionTimeline;

implementation

uses
  System.Classes, System.SysUtils, System.Types, System.UITypes, System.Math,
  System.Generics.Collections, System.Diagnostics, Vcl.Forms, Vcl.Controls,
  Vcl.Graphics, Vcl.StdCtrls, Vcl.ExtCtrls, MotionCore;

const
  Samples = 41;
  MaxPaths = 8;
  Colors: array[0..3] of TColor = ($C8DBC5,$8CBFFF,$FFBE84,$D9A8FC);

type
  TPathSample = record
    Visible: Boolean;
    X, Y: Double;
  end;

  TSymbolCard = class
    Title, Names, Search: string;
    Frames, FPS, Rows: Integer;
    Paths: TArray<TPathSample>;
    Left, Top, W, H: Double;
    constructor Create(Line: TMotionTimeline);
    procedure Draw(Canvas: TCanvas; const Box: TRect; Current: Integer);
  end;

  TGallery = class(TForm)
  private
    FSource: TMotionTimeline;
    Cards: TObjectList<TSymbolCard>;
    Filter: TEdit;
    Items: TListBox;
    Link: TButton;
    HintLabel: TLabel;
    Clock: TStopwatch;
    procedure Refilter(Sender: TObject);
    procedure SelectItem(Sender: TObject);
    procedure Tick(Sender: TObject);
    procedure Accept(Sender: TObject);
    procedure DrawItem(Control: TWinControl; Index: Integer; Rect: TRect;
      State: TOwnerDrawState);
    function Selection: TMotionTimeline;
    procedure Setup(Source: TMotionTimeline);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
  end;

// Match the link command's rules, including ambiguous names. This does not
// require a bound target. Key-only definitions are valid motion templates.
function Usable(Line: TMotionTimeline): Boolean;
var
  I: Integer;
  Probe, T: TMotionTrack;
begin
  Result := False;
  if (Line.Name = '') or (Line.Tracks.Count = 0) or
    (csDestroying in Line.ComponentState) then Exit;
  Probe := TMotionTrack.Create(nil);
  try
    Probe.SourceTimeline := Line;
    for I := 0 to Line.Tracks.Count-1 do
    begin
      T := Line.Tracks[I];
      Probe.SourceTrackName := T.TrackName;
      if Assigned(T.SourceTimeline) or (Probe.EffectiveChannel <> T.Channel) then Exit;
    end;
    Result := True;
  finally
    Probe.Free;
  end;
end;

constructor TSymbolCard.Create(Line: TMotionTimeline);
var
  I, J, N: Integer;
  Pose: TMotionPose;
  Right, Bottom: Double;
  Found: Boolean;
  Labels: TStringBuilder;
begin
  inherited Create;
  Title := Line.Name;
  FPS := Line.FPS;
  Frames := Line.FrameCount;
  Rows := Line.Tracks.Count;
  Labels := TStringBuilder.Create;
  try
    for I := 0 to Rows-1 do
    begin
      if I > 0 then Labels.Append(' / ');
      Labels.Append(Line.Tracks[I].TrackName);
    end;
    Names := Labels.ToString;
  finally
    Labels.Free;
  end;
  Search := UpperCase(Title+' '+Names);
  SetLength(Paths,Min(Rows,MaxPaths)*Samples);
  Found := False;
  Right := 0;
  Bottom := 0;
  for I := 0 to Min(Rows,MaxPaths)-1 do
    for J := 0 to Samples-1 do
    begin
      Pose := Line.Tracks[I].Channel.Sample(Round(J*(Frames-1)/(Samples-1)));
      if not Pose.Visible then Continue;
      N := I*Samples+J;
      Paths[N].Visible := True;
      Paths[N].X := Pose.X;
      Paths[N].Y := Pose.Y;
      if not Found then
      begin
        Left := Pose.X;
        Top := Pose.Y;
        Right := Left;
        Bottom := Top;
        Found := True;
      end;
      Left := Min(Left,Double(Pose.X));
      Top := Min(Top,Double(Pose.Y));
      Right := Max(Right,Double(Pose.X));
      Bottom := Max(Bottom,Double(Pose.Y));
    end;
  W := Right-Left;
  H := Bottom-Top;
end;

procedure TSymbolCard.Draw(Canvas: TCanvas; const Box: TRect; Current: Integer);
var
  I, X, Y: Integer;
  Scale: Double;
  Last: Boolean;
begin
  Canvas.Brush.Color := $352920;
  Canvas.FillRect(Box);
  Scale := Min((Box.Width-16)/Max(1.0,W),(Box.Height-16)/Max(1.0,H));
  Last := False;
  for I := 0 to High(Paths) do
  begin
    if I mod Samples = 0 then
    begin
      Last := False;
      Canvas.Pen.Color := Colors[(I div Samples) mod Length(Colors)];
    end;
    if not Paths[I].Visible then
    begin
      Last := False;
      Continue;
    end;
    X := Box.Left + Box.Width div 2 + Round((Paths[I].X-Left-W/2)*Scale);
    Y := Box.Top + Box.Height div 2 + Round((Paths[I].Y-Top-H/2)*Scale);
    if Last then Canvas.LineTo(X,Y);
    Canvas.MoveTo(X,Y);
    if I mod Samples = Current then
    begin
      Canvas.Brush.Color := Canvas.Pen.Color;
      Canvas.Ellipse(X-3,Y-3,X+4,Y+4);
      Canvas.MoveTo(X,Y);
    end;
    Last := True;
  end;
end;

procedure TGallery.DrawItem(Control: TWinControl; Index: Integer;
  Rect: TRect; State: TOwnerDrawState);
var
  Card: TSymbolCard;
  C: TCanvas;
  Box: TRect;
  Current: Integer;
begin
  if (Index < 0) or (Index >= Items.Count) then Exit;
  Card := TSymbolCard(Items.Items.Objects[Index]);
  C := Items.Canvas;
  C.Brush.Style := bsSolid;
  if Index = Items.ItemIndex then
  begin
    C.Brush.Color := clHighlight;
    C.Font.Color := clHighlightText;
    Current := ((Clock.ElapsedMilliseconds * Card.FPS div 1000) mod Card.Frames)
      * Samples div Card.Frames;
  end
  else
  begin
    C.Brush.Color := clWindow;
    C.Font.Color := clWindowText;
    Current := 0;
  end;
  C.FillRect(Rect);
  Box := Rect;
  Box.Inflate(-6,-6);
  Box.Right := Box.Left + 2*Box.Height;
  Card.Draw(C,Box,Current);
  C.Brush.Style := bsClear;
  Rect.Left := Box.Right + 12;
  C.Font.Style := [fsBold];
  C.TextRect(Rect,Rect.Left,Rect.Top+9,Card.Title);
  C.Font.Style := [];
  C.TextRect(Rect,Rect.Left,Rect.Top+31,Format('%d tracks     %d frames     %d fps',
    [Card.Rows,Card.Frames,Card.FPS]));
  C.TextRect(Rect,Rect.Left,Rect.Top+53,Card.Names);
  C.Brush.Style := bsSolid;
end;

procedure TGallery.SelectItem(Sender: TObject);
begin
  Link.Enabled := Items.ItemIndex >= 0;
  Clock := TStopwatch.StartNew;
  if Link.Enabled then HintLabel.Caption := 'Links consecutive rows starting at the selected track.'
  else if Cards.Count = 0 then HintLabel.Caption := 'Give each track of another timeline a unique name and local keys.'
  else HintLabel.Caption := 'No matches. Try another name.';
  Items.Invalidate;
end;

procedure TGallery.Refilter(Sender: TObject);
var
  Card: TSymbolCard;
  Query: string;
begin
  Query := UpperCase(Trim(Filter.Text));
  Items.Items.BeginUpdate;
  try
    Items.Clear;
    for Card in Cards do
      if (Query = '') or (Pos(Query,Card.Search)>0) then
        Items.Items.AddObject(Card.Title,Card);
    if Items.Count>0 then Items.ItemIndex := 0;
  finally
    Items.Items.EndUpdate;
  end;
  SelectItem(nil);
end;

procedure TGallery.Tick(Sender: TObject);
begin
  if Showing and (Items.ItemIndex >= 0) then Items.Invalidate;
end;

function TGallery.Selection: TMotionTimeline;
var
  C: TComponent;
begin
  Result := nil;
  if (FSource = nil) or (FSource.Owner = nil) or (Items.ItemIndex < 0) then Exit;
  C := FSource.Owner.FindComponent(Items.Items[Items.ItemIndex]);
  if (C is TMotionTimeline) and (C <> FSource) and Usable(TMotionTimeline(C)) then
    Result := TMotionTimeline(C);
end;

procedure TGallery.Accept(Sender: TObject);
begin
  if Selection <> nil then ModalResult := mrOk
  else HintLabel.Caption := 'This symbol changed. Reopen the browser to refresh.';
end;

procedure TGallery.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = FSource) then
  begin
    FSource := nil;
    ModalResult := mrCancel;
  end;
end;

destructor TGallery.Destroy;
begin
  inherited;
  Cards.Free;
end;

procedure TGallery.Setup(Source: TMotionTimeline);
var
  I: Integer;
  C: TComponent;
  CancelButton: TButton;
  Timer: TTimer;
begin
  FSource := Source;
  Source.FreeNotification(Self);
  Caption := 'Motion symbol library';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  ClientWidth := 620;
  ClientHeight := 558;
  Cards := TObjectList<TSymbolCard>.Create(True);
  for I := 0 to Source.Owner.ComponentCount-1 do
  begin
    C := Source.Owner.Components[I];
    if (C is TMotionTimeline) and (C <> Source) and Usable(TMotionTimeline(C)) then
      Cards.Add(TSymbolCard.Create(TMotionTimeline(C)));
  end;
  Filter := TEdit.Create(Self);
  Filter.Parent := Self;
  Filter.SetBounds(16,16,588,26);
  Filter.TextHint := 'Search timelines and track names';
  Filter.OnChange := Refilter;
  Items := TListBox.Create(Self);
  Items.Parent := Self;
  Items.SetBounds(16,54,588,402);
  Items.Style := lbOwnerDrawFixed;
  Items.ItemHeight := 80;
  Items.OnDrawItem := DrawItem;
  Items.OnClick := SelectItem;
  Items.OnDblClick := Accept;
  HintLabel := TLabel.Create(Self);
  HintLabel.Parent := Self;
  HintLabel.SetBounds(16,468,588,22);
  Link := TButton.Create(Self);
  Link.Parent := Self;
  Link.SetBounds(390,510,108,30);
  Link.Caption := 'Link symbol';
  Link.Default := True;
  Link.OnClick := Accept;
  CancelButton := TButton.Create(Self);
  CancelButton.Parent := Self;
  CancelButton.SetBounds(508,510,96,30);
  CancelButton.Caption := 'Cancel';
  CancelButton.Cancel := True;
  CancelButton.ModalResult := mrCancel;
  Refilter(nil);
  ActiveControl := Filter;
  Timer := TTimer.Create(Self);
  Timer.Interval := 66;
  Timer.OnTimer := Tick;
end;

function ChooseMotionSymbol(Source: TMotionTimeline): TMotionTimeline;
var
  Gallery: TGallery;
begin
  Result := nil;
  if (Source = nil) or (Source.Owner = nil) then Exit;
  Gallery := TGallery.CreateNew(nil);
  try
    Gallery.Setup(Source);
    if Gallery.ShowModal = mrOk then Result := Gallery.Selection;
  finally
    Gallery.Free;
  end;
end;

end.
