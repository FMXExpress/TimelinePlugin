unit MotionPresets;

interface

uses
  MotionCore;

type
  TMotionPreset = (mpFadeIn, mpFadeOut, mpSlideIn, mpPulse, mpSpin, mpBounce);

const
  PresetNames: array[TMotionPreset] of string =
    ('Fade in', 'Fade out', 'Slide in', 'Pulse', 'Spin', 'Bounce');

// Inclusive range. The caller checks for conflicts and supplies the base pose.
procedure ApplyPreset(Channel: TMotionChannel; const Pose: TMotionPose;
  Kind: TMotionPreset; First, Last: Integer);

implementation

uses
  System.SysUtils;

procedure ApplyPreset(Channel: TMotionChannel; const Pose: TMotionPose;
  Kind: TMotionPreset; First, Last: Integer);
var
  Base, Accent, Finish: TMotionPose;
  Span, Contact: Integer;
begin
  if Channel = nil then raise EArgumentNilException.Create('Channel');
  if (First < 0) or (Last >= MaxMotionFrames) or (First > Last) then
    raise ERangeError.Create('Invalid preset range');
  Span := Last - First;
  if Span < 3 then raise ERangeError.Create('Select at least four frames');
  Base := Pose;
  Base.Visible := True;
  Accent := Base;
  Finish := Base;
  case Kind of
    mpFadeIn:
      begin
        Accent.Opacity := 0;
        Channel.Put(First, Accent, meInOut);
      end;
    mpFadeOut:
      begin
        Channel.Put(First, Base, meInOut);
        // A blank endpoint would suppress interpolation into it.
        Finish.Opacity := 0;
      end;
    mpSlideIn:
      begin
        Accent.X := Base.X - 120;
        Channel.Put(First, Accent, meOut);
      end;
    mpPulse:
      begin
        Channel.Put(First, Base, meInOut);
        Accent.ScaleX := Base.ScaleX * 1.2;
        Accent.ScaleY := Base.ScaleY * 1.2;
        Channel.Put(First + Span div 2, Accent, meInOut);
      end;
    mpSpin:
      begin
        Channel.Put(First, Base, meLinear);
        Finish.Angle := Base.Angle + 360;
      end;
    mpBounce:
      begin
        Channel.Put(First, Base, meOut);
        Accent.Y := Base.Y - 64;
        if Span >= 6 then
        begin
          Contact := First + (2 * Span) div 3;
          Channel.Put(First + Span div 3, Accent, meIn);
          Channel.Put(Contact, Base, meOut);
          Accent.Y := Base.Y - 16;
          Channel.Put(Contact + (Last - Contact) div 2, Accent, meIn);
        end
        else
          Channel.Put(First + Span div 2, Accent, meIn);
      end;
  end;
  Channel.Put(Last, Finish, meHold);
end;

end.
