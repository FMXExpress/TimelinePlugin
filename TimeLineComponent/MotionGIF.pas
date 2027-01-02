unit MotionGIF;

interface

uses FMX.Graphics, MotionTimeline;

type
  TMotionFrameSink = reference to procedure(Frame: Integer; Image: TBitmap);

procedure RenderMotionFrames(Tracks: TMotionTracks; Duration: Integer;
  Root: TMotionTimeline; const Sink: TMotionFrameSink);

procedure ExportMotionGIF(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline);

implementation

uses
  System.SysUtils, System.Classes, System.Types, System.Math, System.Math.Vectors,
  FMX.Types, FMX.Controls, FMX.Objects, FMX.Forms, FMX.StdCtrls,
  MotionCore;

type
  TLayer = record
    Track: TMotionTrack;
    Line: TMotionTimeline;
    Parent: Integer;
  end;

procedure Put(S: TStream; B: Byte);
begin
  S.WriteBuffer(B,1);
end;

procedure Pair(S: TStream; Value: Integer);
begin
  Put(S,Value and 255);
  Put(S,Value shr 8);
end;

procedure Header(S: TStream; W,H: Integer; Loop: Boolean);
var
  I: Integer;
  Signature: AnsiString;
begin
  Signature := 'GIF89a';
  S.WriteBuffer(Signature[1],6);
  Pair(S,W);
  Pair(S,H);
  Put(S,$F7);
  Put(S,255);
  Put(S,0);
  // Fixed RGB332 palette makes adjacent frames use identical colors.
  for I := 0 to 255 do
  begin
    Put(S,(I shr 5)*255 div 7);
    Put(S,((I shr 2) and 7)*255 div 7);
    Put(S,(I and 3)*85);
  end;
  if Loop then
  begin
    Put(S,$21); Put(S,$FF); Put(S,11);
    Signature := 'NETSCAPE2.0'#3#1#0#0#0;
    S.WriteBuffer(Signature[1],Length(Signature));
  end;
end;

procedure WriteFrame(S: TStream; B: TBitmap; Delay: Integer);
const
  ClearCode = 256;
  EndCode = 257;
var
  Block: array[0..254] of Byte;
  Keys, Codes: array[0..1023] of Integer;
  Data: TBitmapData;
  Bits, Used, Count, Next, X,Y, Prefix, Pixel, Key, Slot: Integer;
  RGB: Cardinal;
  procedure Flush;
  begin
    Put(S,Count);
    if Count > 0 then S.WriteBuffer(Block,Count);
    Count := 0;
  end;
  procedure Emit(Code: Integer);
  begin
    Bits := Bits or (Code shl Used);
    Inc(Used,9);
    while Used >= 8 do
    begin
      Block[Count] := Bits and 255;
      Inc(Count);
      if Count = Length(Block) then Flush;
      Bits := Bits shr 8;
      Dec(Used,8);
    end;
  end;
  procedure ResetCodes;
  begin
    // Reset just before a wider code is required. No variable-width
    // dictionary or per-pixel heap allocations.
    Emit(ClearCode);
    FillChar(Keys,SizeOf(Keys),$FF);
    Next := EndCode+1;
  end;
begin
  Put(S,$21); Put(S,$F9); Put(S,4); Put(S,4);
  Pair(S,Delay);
  Pair(S,0);
  Put(S,$2C);
  Pair(S,0); Pair(S,0);
  Pair(S,B.Width); Pair(S,B.Height);
  Put(S,0);
  Put(S,8);
  Bits := 0;
  Used := 0;
  Count := 0;
  Prefix := -1;
  ResetCodes;
  if not B.Map(TMapAccess.Read,Data) then raise EInvalidOp.Create('Cannot read GIF bitmap');
  try
    for Y := 0 to B.Height-1 do
      for X := 0 to B.Width-1 do
      begin
        RGB := Data.GetPixel(X,Y);
        Pixel := Integer(((RGB shr 16) and $E0) or ((RGB shr 11) and $1C) or ((RGB shr 6) and 3));
        if Prefix < 0 then
        begin
          Prefix := Pixel;
          Continue;
        end;
        Key := Prefix*256 + Pixel;
        Slot := (Prefix*37 + Pixel) and 1023;
        while (Keys[Slot] <> -1) and (Keys[Slot] <> Key) do Slot := (Slot+1) and 1023;
        if Keys[Slot] = Key then Prefix := Codes[Slot]
        else
        begin
          Emit(Prefix);
          if Next < 510 then
          begin
            Keys[Slot] := Key;
            Codes[Slot] := Next;
            Inc(Next);
          end
          else ResetCodes;
          Prefix := Pixel;
        end;
      end;
  finally
    B.Unmap(Data);
  end;
  Emit(Prefix);
  Emit(EndCode);
  if Used > 0 then
  begin
    Block[Count] := Bits and 255;
    Inc(Count);
  end;
  if Count > 0 then Flush;
  Put(S,0);
end;

procedure Paint(C: TCanvas; Target: TControl; Alpha: Single);
var
  R: TRectF;
  Radius, X,Y: Single;
  Shape: TShape;
  Caption: string;
begin
  R := RectF(0,0,Target.Width,Target.Height);
  if (Target is TRectangle) or (Target is TEllipse) or (Target is TCircle) then
  begin
    Shape := TShape(Target);
    C.Fill.Assign(Shape.Fill);
    C.Stroke.Assign(Shape.Stroke);
    if Target is TRectangle then
    begin
      X := TRectangle(Target).XRadius;
      Y := TRectangle(Target).YRadius;
      if C.Fill.Kind <> TBrushKind.None then C.FillRect(R,X,Y,AllCorners,Alpha);
      if C.Stroke.Kind <> TBrushKind.None then C.DrawRect(R,X,Y,AllCorners,Alpha);
    end
    else
    begin
      if Target is TCircle then
      begin
        Radius := Min(Target.Width,Target.Height)/2;
        X := Target.Width/2;
        Y := Target.Height/2;
        R := RectF(X-Radius,Y-Radius,X+Radius,Y+Radius);
      end;
      if C.Fill.Kind <> TBrushKind.None then C.FillEllipse(R,Alpha);
      if C.Stroke.Kind <> TBrushKind.None then C.DrawEllipse(R,Alpha);
    end;
    Exit;
  end;
  if Target is TImage then
  begin
    if not TImage(Target).Bitmap.IsEmpty then
      C.DrawBitmap(TImage(Target).Bitmap,TImage(Target).Bitmap.BoundsF,R,Alpha);
    Exit;
  end;
  C.Fill.Kind := TBrushKind.Solid;
  C.Fill.Color := $FF000000;
  if Target is TText then Caption := TText(Target).Text
  else if Target is TLabel then Caption := TLabel(Target).Text
  else
  begin
    C.Fill.Color := $FF41536B;
    C.FillRect(R,0,0,AllCorners,Alpha);
    C.Fill.Color := $FFFFFFFF;
    if Target is TButton then Caption := TButton(Target).Text else Caption := Target.Name;
  end;
  C.FillText(R,Caption,False,Alpha,[],TTextAlign.Center,TTextAlign.Center);
end;

procedure RenderMotionFrames(Tracks: TMotionTracks; Duration: Integer;
  Root: TMotionTimeline; const Sink: TMotionFrameSink);
const
  MaxLayers = 1024;
var
  Layers: TArray<TLayer>;
  Count, Visited, I,J,F,W,H: Integer;
  Bitmap: TBitmap;
  Canvas: TCanvas;

  procedure Collect(Line: TMotionTimeline; Rows: TMotionTracks; Depth: Integer);
  var
    K, Slot: Integer;
    T: TMotionTrack;
    Child: TMotionTimeline;
  begin
    Inc(Visited);
    if (Depth > 64) or (Visited > MaxLayers) then
      raise ERangeError.Create('Timeline tree exceeds raster limits');
    for K := 0 to Rows.Count-1 do
    begin
      T := Rows[K];
      if T.Target = nil then Continue;
      Slot := 0;
      while (Slot < Count) and (Layers[Slot].Track.Target <> T.Target) do Inc(Slot);
      if Slot = Count then
      begin
        if (Count = MaxLayers) or (Duration > 200000 div (Count+1)) then
          raise ERangeError.Create('Raster export exceeds 1024 layers or 200000 layer frames');
        Inc(Count);
      end
      else if T.EffectiveChannel.Count = 0 then Continue;
      Layers[Slot].Track := T;
      Layers[Slot].Line := Line;
      Layers[Slot].Parent := -1;
    end;
    if Line = nil then Exit;
    for K := 0 to Line.ChildCount-1 do
    begin
      Child := Line.ChildAt(K);
      Collect(Child,Child.Tracks,Depth+1);
    end;
  end;

  function LocalFrame(Line: TMotionTimeline; Frame: Integer): Integer;
  begin
    if (Line = nil) or (Line = Root) then Exit(Frame);
    Result := Line.MapParentFrame(LocalFrame(Line.ParentTimeline,Frame));
  end;

  procedure Draw(Index, Depth: Integer; const Base: TMatrix; Alpha: Single);
  var
    K: Integer;
    T: TMotionTrack;
    P: TMotionPose;
    A: TMotionChannel;
    X,Y: Single;
    M: TMatrix;
    State: TCanvasSaveState;
    Path: TPathData;
  begin
    if Depth > 64 then raise ERangeError.Create('Control tree exceeds raster limits');
    T := Layers[Index].Track;
    if T.Hidden or T.Guide then Exit;
    A := T.EffectiveChannel;
    if A.Count = 0 then P := T.Capture
    else P := T.SamplePose(LocalFrame(Layers[Index].Line,F));
    if not P.Visible or (P.Opacity <= 0) or (P.ScaleX = 0) or (P.ScaleY = 0) then Exit;
    Alpha := Alpha*P.Opacity;
    X := T.Target.Width*T.EffectivePivotX;
    Y := T.Target.Height*T.EffectivePivotY;
    M := TMatrix.CreateTranslation(-X,-Y) * TMatrix.CreateScaling(P.ScaleX,P.ScaleY)
      * TMatrix.CreateRotation(DegToRad(P.Angle)) * TMatrix.CreateTranslation(P.X+X,P.Y+Y) * Base;
    State := Canvas.SaveState;
    try
      Canvas.SetMatrix(M);
      if T.IsPath then
      begin
        Path := TPathData.Create;
        try
          if T.Morph<>'' then Path.Data := T.PolygonPath(LocalFrame(Layers[Index].Line,F))
          else Path.Assign(TPath(T.Target).Data);
          Canvas.Fill.Assign(TPath(T.Target).Fill);
          Canvas.Stroke.Assign(TPath(T.Target).Stroke);
          if Canvas.Fill.Kind<>TBrushKind.None then Canvas.FillPath(Path,Alpha);
          if Canvas.Stroke.Kind<>TBrushKind.None then Canvas.DrawPath(Path,Alpha);
        finally
          Path.Free;
        end;
      end
      else Paint(Canvas,T.Target,Alpha);
      if T.Mask then Canvas.IntersectClipRect(RectF(0,0,T.Target.Width,T.Target.Height));
      for K := 0 to Count-1 do
        if Layers[K].Parent = Index then Draw(K,Depth+1,M,Alpha);
    finally
      Canvas.RestoreState(State);
    end;
  end;

begin
  if (Tracks = nil) or (Duration < 1) or (Duration > 10000) or not Assigned(Sink) then
    raise EArgumentException.Create('Expected a frame sink and 1..10000 frames');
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
  if (W < 1) or (H < 1) or (W > 4096) or (H > 4096) or
     (Int64(W)*H*Duration > 100000000) then
    raise ERangeError.Create('Raster export exceeds 4096 pixels per side or 100 million total pixels');
  Bitmap := TBitmap.Create(W,H);
  try
    Canvas := Bitmap.Canvas;
    for F := 0 to Duration-1 do
    begin
      if not Canvas.BeginScene then raise EInvalidOp.Create('Cannot render animation frame');
      try
        Canvas.Clear($FFFFFFFF);
        for I := 0 to Count-1 do
          if Layers[I].Parent < 0 then Draw(I,0,TMatrix.Identity,1);
      finally
        Canvas.EndScene;
      end;
      Sink(F,Bitmap);
    end;
  finally
    Bitmap.Free;
  end;
end;

procedure ExportMotionGIF(const FileName: string; Tracks: TMotionTracks;
  Duration, FPS: Integer; Root: TMotionTimeline);
var
  S: TMemoryStream;
begin
  if (FPS < 1) or (FPS > 100) then
    raise EArgumentException.Create('GIF requires 1..100 fps');
  S := TMemoryStream.Create;
  try
    RenderMotionFrames(Tracks,Duration,Root,
      procedure(F: Integer; Image: TBitmap)
      begin
        if F = 0 then Header(S,Image.Width,Image.Height,(Root = nil) or Root.Loop);
        WriteFrame(S,Image,((F+1)*100+FPS div 2) div FPS - (F*100+FPS div 2) div FPS);
      end);
    Put(S,$3B);
    S.SaveToFile(FileName);
  finally
    S.Free;
  end;
end;

end.
