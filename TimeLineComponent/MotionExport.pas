unit MotionExport;

interface

uses MotionTimeline;

function MotionSVGText(Tracks: TMotionTracks; Duration, FPS: Integer;
  Root: TMotionTimeline): string;
procedure ExportMotionSVG(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline);

implementation

uses
  System.SysUtils, System.Classes, System.Math, System.IOUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Objects,
  FMX.Graphics, FMX.StdCtrls, MotionCore;

type
  TLayer = record
    Track: TMotionTrack;
    Timeline: TMotionTimeline;
    Parent: Integer;
  end;

var
  SVGFormat: TFormatSettings;

function Num(V: Double): string;
begin
  if IsNan(V) or IsInfinite(V) then
    raise EArgumentException.Create('Invalid SVG coordinate');
  Result := FloatToStrF(V, ffGeneral, 10, 0, SVGFormat);
end;

function XMLText(const S: string): string;
var
  I: Integer;
begin
  if Length(S) > 4096 then raise ERangeError.Create('SVG caption too long');
  Result := S;
  for I := 1 to Length(Result) do
    if (Ord(Result[I]) < 32) or (Ord(Result[I]) >= $FFFE) then Result[I] := ' ';
  Result := StringReplace(Result, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
end;

function Paint(const Kind: string; Color: Cardinal; Empty: Boolean): string;
begin
  if Empty then Exit(' ' + Kind + '="none"');
  Result := ' ' + Kind + '="#' + IntToHex(Integer(Color and $FFFFFF),6) +
    '" ' + Kind + '-opacity="' + Num((Color shr 24)/255) + '"';
end;

function Visual(C: TControl): string;
var
  S: TShape;
  W, H, R: Double;
  Style, Caption, Size: string;
begin
  W := C.Width;
  H := C.Height;
  Size := ' width="' + Num(W) + '" height="' + Num(H) + '"';
  if (C is TRectangle) or (C is TEllipse) or (C is TCircle) then
  begin
    S := TShape(C);
    Style := Paint('fill', S.Fill.Color, S.Fill.Kind = TBrushKind.None) +
      Paint('stroke', S.Stroke.Color, S.Stroke.Kind = TBrushKind.None) +
      ' stroke-width="' + Num(S.Stroke.Thickness) + '"/>';
    if C is TRectangle then
      Exit('<rect' + Size + ' rx="' + Num(TRectangle(C).XRadius) +
        '" ry="' + Num(TRectangle(C).YRadius) + '"' + Style);
    R := Min(W,H)/2;
    if C is TCircle then
      Exit('<circle cx="' + Num(W/2) + '" cy="' + Num(H/2) +
        '" r="' + Num(R) + '"' + Style);
    Exit('<ellipse cx="' + Num(W/2) + '" cy="' + Num(H/2) +
      '" rx="' + Num(W/2) + '" ry="' + Num(H/2) + '"' + Style);
  end;
  Result := '';
  if C is TText then Caption := TText(C).Text
  else if C is TLabel then Caption := TLabel(C).Text
  else
  begin
    Result := '<rect' + Size + ' fill="#41536B"/>';
    if C is TButton then Caption := TButton(C).Text else Caption := C.Name;
  end;
  Result := Result + '<text x="' + Num(W/2) + '" y="' + Num(H/2) +
    '" text-anchor="middle" dominant-baseline="middle" font-family="sans-serif"' +
    ' font-size="14"';
  if not ((C is TText) or (C is TLabel)) then Result := Result + ' fill="white"';
  Result := Result + '>' + XMLText(Caption) + '</text>';
end;

procedure ExportMotionSVG(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline);
begin
  TFile.WriteAllText(FileName,MotionSVGText(Tracks,Duration,FPS,Root),TEncoding.UTF8);
end;

function MotionSVGText(Tracks: TMotionTracks; Duration, FPS: Integer;
  Root: TMotionTimeline): string;
const
  MaxLayers = 2048;
  MaxSamples = 200000;
  MaxDepth = 64;
var
  Layers: TArray<TLayer>;
  Count, I, J, Visited: Integer;
  W, H: Double;
  Output: TStringBuilder;
  Timing: string;

  procedure Collect(Line: TMotionTimeline; Rows: TMotionTracks; Depth: Integer);
  var
    K, Slot: Integer;
    T: TMotionTrack;
    Child: TMotionTimeline;
  begin
    Inc(Visited);
    if (Depth > MaxDepth) or (Visited > MaxLayers) then
      raise ERangeError.Create('Timeline tree exceeds SVG limits');
    for K := 0 to Rows.Count - 1 do
    begin
      T := Rows[K];
      if T.Target = nil then Continue;
      Slot := 0;
      while (Slot < Count) and (Layers[Slot].Track.Target <> T.Target) do Inc(Slot);
      if Slot = Count then
      begin
        if (Count = MaxLayers) or (Duration > MaxSamples div (Count+1)) then
          raise ERangeError.Create('SVG exceeds 2048 layers or 200000 layer frames');
        Inc(Count);
      end
      else if T.EffectiveChannel.Count = 0 then Continue;
      Layers[Slot].Track := T;
      Layers[Slot].Timeline := Line;
      Layers[Slot].Parent := -1;
    end;
    if Line = nil then Exit;
    for K := 0 to Line.ChildCount-1 do
    begin
      Child := Line.ChildAt(K);
      Collect(Child,Child.Tracks,Depth+1);
    end;
  end;

  function LocalFrame(Line: TMotionTimeline; F: Integer): Integer;
  begin
    if (Line = nil) or (Line = Root) then Exit(F);
    Result := Line.MapParentFrame(LocalFrame(Line.ParentTimeline,F));
  end;

  procedure WriteMotion(const Layer: TLayer);
  var
    C: TControl;
    A: TMotionChannel;
    P: TMotionPose;
    F, K, Local: Integer;
    Line: TMotionTimeline;
    CX, CY: Double;
    Values: array[0..3] of TStringBuilder;
    First: array[0..3] of string;
    Changed: array[0..3] of Boolean;
    procedure Add(Index: Integer; const Value: string);
    begin
      if F = 0 then First[Index] := Value
      else
      begin
        Values[Index].Append(';');
        if Value <> First[Index] then Changed[Index] := True;
      end;
      Values[Index].Append(Value);
    end;
    procedure Transform(Index: Integer; const Kind: string);
    begin
      Output.Append('<g transform="' + Kind + '(' + First[Index] + ')">');
      if Changed[Index] then
        Output.Append('<animateTransform attributeName="transform" type="' + Kind +
          '" values="' + Values[Index].ToString + '"' + Timing);
    end;
  begin
    C := Layer.Track.Target;
    A := Layer.Track.EffectiveChannel;
    CX := C.Width * Layer.Track.EffectivePivotX;
    CY := C.Height * Layer.Track.EffectivePivotY;
    for K := 0 to 3 do Values[K] := nil;
    try
      for K := 0 to 3 do
      begin
        Values[K] := TStringBuilder.Create;
        Changed[K] := False;
      end;
      P := Layer.Track.Capture;
      for F := 0 to Duration-1 do
      begin
        if A.Count > 0 then
        begin
          Local := F;
          Line := Layer.Timeline;
          // Map from the root down to the leaf, never moving a live playhead.
          Local := LocalFrame(Line,Local);
          P := Layer.Track.SamplePose(Local);
        end;
        Add(0,Num(P.X+CX) + ' ' + Num(P.Y+CY));
        Add(1,Num(P.Angle));
        Add(2,Num(P.ScaleX) + ' ' + Num(P.ScaleY));
        if P.Visible then Add(3,Num(P.Opacity)) else Add(3,'0');
        if A.Count = 0 then Break;
      end;
      Output.Append('<g opacity="' + First[3] + '">');
      if Changed[3] then Output.Append('<animate attributeName="opacity" values="' +
        Values[3].ToString + '"' + Timing);
      Transform(0,'translate');
      Transform(1,'rotate');
      Transform(2,'scale');
      Output.Append('<g transform="translate(' + Num(-CX) + ' ' + Num(-CY) + ')">');
    finally
      for K := 0 to 3 do Values[K].Free;
    end;
  end;

  procedure WritePolygon(Index: Integer; Clip: Boolean);
  var
    T: TMotionTrack;
    F: Integer;
    Shape: TShape;
    Path: string;
  begin
    T := Layers[Index].Track;
    Shape := TShape(T.Target);
    Output.Append('<path d="' + T.PolygonPath(LocalFrame(Layers[Index].Timeline,0)) + '"');
    if not Clip then
      Output.Append(Paint('fill',Shape.Fill.Color,Shape.Fill.Kind=TBrushKind.None)+
        Paint('stroke',Shape.Stroke.Color,Shape.Stroke.Kind=TBrushKind.None)+
        ' stroke-width="'+Num(Shape.Stroke.Thickness)+'"');
    Output.Append('><animate attributeName="d" values="');
    for F := 0 to Duration-1 do
    begin
      Path := T.PolygonPath(LocalFrame(Layers[Index].Timeline,F));
      if Output.Length+Length(Path)>16000000 then
        raise ERangeError.Create('Polygon animation exceeds SVG size limit');
      if F>0 then Output.Append(';');
      Output.Append(Path);
    end;
    Output.Append('"'+Timing+'</path>');
  end;

  procedure WriteLayer(Index, Depth: Integer);
  var
    K: Integer;
    T: TMotionTrack;
    ID: string;
  begin
    if Depth > MaxDepth then raise ERangeError.Create('Control tree exceeds SVG limits');
    T := Layers[Index].Track;
    if T.Hidden or T.Guide then Exit;
    WriteMotion(Layers[Index]);
    if T.IsPath and (T.Morph<>'') then WritePolygon(Index,False)
    else Output.Append(Visual(T.Target));
    if T.Mask then
    begin
      ID := 'clip' + IntToStr(Index);
      Output.Append('<clipPath id="' + ID + '">');
      if T.IsPath and (T.Morph<>'') then WritePolygon(Index,True)
      else Output.Append('<rect width="' + Num(T.Target.Width) +
        '" height="' + Num(T.Target.Height) + '"/>');
      Output.Append('</clipPath><g clip-path="url(#' + ID + ')">');
    end;
    for K := 0 to Count-1 do
      if Layers[K].Parent = Index then WriteLayer(K,Depth+1);
    if T.Mask then Output.Append('</g>');
    Output.AppendLine('</g></g></g></g></g>');
  end;

begin
  if (Tracks = nil) or (Duration < 1) or (Duration > MaxSamples) or
     (FPS < 1) or (FPS > 240) then raise EArgumentException.Create('Invalid SVG timeline');
  SetLength(Layers,MaxLayers);
  Count := 0;
  Visited := 0;
  Collect(Root,Tracks,0);
  W := 640;
  H := 360;
  for I := 0 to Count-1 do
  begin
    if Layers[I].Track.Target.Parent is TForm then
    begin
      W := TForm(Layers[I].Track.Target.Parent).ClientWidth;
      H := TForm(Layers[I].Track.Target.Parent).ClientHeight;
    end;
    for J := 0 to Count-1 do
      if Layers[I].Track.Target.Parent = Layers[J].Track.Target then
      begin
        Layers[I].Parent := J;
        Break;
      end;
  end;
  Timing := ' calcMode="discrete" dur="' + Num(Duration/FPS) + 's"';
  if Assigned(Root) and not Root.Loop then Timing := Timing + ' fill="freeze"/>'
  else Timing := Timing + ' repeatCount="indefinite"/>';
  Output := TStringBuilder.Create;
  try
    Output.AppendLine('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' +
      Num(W) + ' ' + Num(H) + '" width="' + Num(W) + '" height="' + Num(H) + '">');
    for I := 0 to Count-1 do
      if Layers[I].Parent < 0 then WriteLayer(I,0);
    Output.AppendLine('</svg>');
    Result := Output.ToString;
  finally
    Output.Free;
  end;
end;

initialization
  SVGFormat := TFormatSettings.Invariant;

end.
