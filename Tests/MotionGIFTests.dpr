program MotionGIFTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, FMX.Forms, FMX.Objects,
  MotionCore in '..\TimeLineComponent\MotionCore.pas',
  MotionProperties in '..\TimeLineComponent\MotionProperties.pas',
  MotionShapes in '..\TimeLineComponent\MotionShapes.pas',
  MotionScenes in '..\TimeLineComponent\MotionScenes.pas',
  {$IFDEF MSWINDOWS}
  MotionAudio in '..\TimeLineComponent\MotionAudio.pas',
  {$ENDIF}
  MotionTimeline in '..\TimeLineComponent\MotionTimeline.pas',
  MotionGIF in '..\TimeLineComponent\MotionGIF.pas';

procedure Check(Condition: Boolean; const Msg: string);
begin
  if not Condition then raise Exception.Create(Msg);
end;

// Decode the exporter's non-interlaced RGB332 frames and verify actual pixels.
procedure Verify(const Bytes: TBytes; Loop: Boolean);
var
  Posn, Frame, Ticks: Integer;
  function ReadByte: Integer;
  begin
    Check(Posn < Length(Bytes),'truncated GIF');
    Result := Bytes[Posn];
    Inc(Posn);
  end;
  function ReadPair: Integer;
  begin
    Result := ReadByte;
    Inc(Result,ReadByte shl 8);
  end;
  procedure Expect(Value: Integer);
  begin
    Check(ReadByte = Value,'wrong GIF block');
  end;
  procedure Decode;
  var
    Table: array[0..511] of RawByteString;
    Entry, Prev: RawByteString;
    I, Bits, Used, Code, Next, Left, Pixel, Sample, Other: Integer;
  begin
    for I := 0 to 255 do Table[I] := AnsiChar(I);
    Expect(8);
    Bits := 0;
    Used := 0;
    Left := 0;
    Pixel := 0;
    Next := 258;
    Sample := 10 + 10*640;
    Other := Sample + 30;
    if Frame = 2 then
    begin
      Other := Sample;
      Inc(Sample,30);
    end;
    while True do
    begin
      while Used < 9 do
      begin
        if Left = 0 then Left := ReadByte;
        Check(Left > 0,'missing GIF end code');
        Bits := Bits or (ReadByte shl Used);
        Dec(Left);
        Inc(Used,8);
      end;
      Code := Bits and 511;
      Bits := Bits shr 9;
      Dec(Used,9);
      if Code = 257 then Break;
      if Code = 256 then
      begin
        Next := 258;
        Prev := '';
        Continue;
      end;
      Check((Code < Next) or ((Code = Next) and (Prev <> '')),'invalid LZW code');
      if Code = Next then Entry := Prev + Prev[1] else Entry := Table[Code];
      if Prev <> '' then
      begin
        Check(Next < 512,'LZW dictionary overflow');
        Table[Next] := Prev + Entry[1];
        Inc(Next);
      end;
      for I := 1 to Length(Entry) do
      begin
        if Pixel = Sample then Check(Ord(Entry[I]) = 0,'nested black rectangle missing');
        if Pixel = Other then Check(Ord(Entry[I]) = 255,'guide or previous frame leaked');
        Inc(Pixel);
      end;
      Prev := Entry;
    end;
    Check((Pixel = 640*360) and (Left = 0),'wrong GIF pixel count or padding');
    Expect(0);
  end;
begin
  Posn := 0;
  Check(TEncoding.ASCII.GetString(Bytes,0,6) = 'GIF89a','signature');
  Posn := 6;
  Check(ReadPair = 640,'width');
  Check(ReadPair = 360,'height');
  Expect($F7);
  Inc(Posn,2+768);
  if Loop then
  begin
    Expect($21); Expect($FF); Expect(11);
    Check(TEncoding.ASCII.GetString(Bytes,Posn,11) = 'NETSCAPE2.0','loop tag');
    Inc(Posn,11);
    Expect(3); Expect(1); Expect(0); Expect(0); Expect(0);
  end;
  Ticks := 0;
  for Frame := 0 to 3 do
  begin
    Expect($21); Expect($F9); Expect(4); Expect(4);
    Inc(Ticks,ReadPair);
    Check(Ticks = ((Frame+1)*100 + 12) div 24,'frame timing');
    Expect(0); Expect(0); Expect($2C);
    Inc(Posn,8);
    Expect(0);
    Decode;
  end;
  Expect($3B);
  Check(Posn = Length(Bytes),'trailing data');
end;

procedure Run;
var
  Owner: TComponent;
  Root, Child: TMotionTimeline;
  Box, Guide: TRectangle;
  T: TMotionTrack;
  Name: string;
begin
  Name := System.IOUtils.TPath.GetTempFileName;
  Owner := TComponent.Create(nil);
  try
    Root := TMotionTimeline.Create(Owner);
    Child := TMotionTimeline.Create(Owner);
    Guide := TRectangle.Create(Owner);
    Guide.SetBounds(0,0,60,30);
    Guide.Fill.Color := $FF000000;
    Root.Tracks.Bind(Guide).Guide := True;
    Box := TRectangle.Create(Owner);
    Box.SetBounds(0,0,20,20);
    Box.Fill.Color := $FF000000;
    T := Child.Tracks.Bind(Box);
    T.Channel.Put(1,TMotionPose.AtXY(30,0),meHold);
    Child.FrameCount := 2;
    Child.ParentStart := 1;
    Child.ParentTimeline := Root;
    Root.Seek(2);
    Root.Loop := True;
    ExportMotionGIF(Name,Root.Tracks,4,24,Root);
    Verify(TFile.ReadAllBytes(Name),True);
    Root.Loop := False;
    ExportMotionGIF(Name,Root.Tracks,4,24,Root);
    Check((Root.CurrentFrame=2) and (Child.CurrentFrame=1) and
      (Box.Position.X=30),'GIF export changed runtime');
    try
      ExportMotionGIF(Name,Root.Tracks,1,101,Root);
      Check(False,'unsupported GIF rate accepted');
    except
      on EArgumentException do ;
    end;
    Verify(TFile.ReadAllBytes(Name),False);
  finally
    Owner.Free;
    TFile.Delete(Name);
  end;
end;

begin
  try
    Application.Initialize;
    Run;
    Writeln('PASS MotionGIFTests');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName,': ',E.Message);
      ExitCode := 1;
    end;
  end;
end.
