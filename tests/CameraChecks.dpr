program CameraChecks;

{$IFNDEF FIRELINUX_CAMERA_TEST}
  {$MESSAGE FATAL 'Build CameraChecks in its own DCU directory with FIRELINUX_CAMERA_TEST'}
{$ENDIF}

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.IOUtils,
  Posix.Unistd, Posix.Stdio, FireLinux.Camera.Pixels, FireLinux.V4L2, FireLinux.Posix, FireLinux.Api, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TCameraTests = class
  public
    [TestCase('YUYV', '0')]
    [TestCase('UYVY', '1')]
    [TestCase('NV12', '2')]
    [TestCase('NV21', '3')]
    [TestCase('YUV420', '4')]
    [TestCase('YVU420', '5')]
    [TestCase('GREY', '6')]
    [TestCase('RGB24', '7')]
    [TestCase('BGR24', '8')]
    [TestCase('BGR32', '9')]
    [TestCase('XBGR32', '10')]
    [TestCase('ABGR32', '11')]
    procedure FrameFormat(Index: Integer);
    [Test]
    procedure InvalidDimensions;
    [Test]
    procedure PaddedBgr;
    [Test]
    procedure MotionJpeg;
    [Test]
    procedure StartAndStopCapture;
  end;

  PFormat = ^TCameraFormat;

const
  Frame: array[0..15] of Byte = (255, 0, 0, 0, 255, 0, 66, 66, 0, 0, 255, 255, 255, 255, 99, 99);

var
  Camera: Pointer;
  Delivered, Enumerated: Integer;

function FakeOpen(const Name: string): Integer;
begin
  if Name <> '/dev/video-test' then
    Exit(-1);
  Result := CreateAnonymousFile(SizeOf(Frame));
  Assert.IsTrue((Result >= 0) and WriteAll(Result, @Frame, SizeOf(Frame)), 'Create camera frame');
  Assert.IsTrue(lseek(Result, 0, SEEK_SET) = 0, 'Rewind camera frame');
end;

function VideoControl(Fd: Integer; Request: Cardinal; Arg: Pointer): Integer;
begin
  Result := 0;
  case Request of
    $80685600: // VIDIOC_QUERYCAP: single-plane video capture with read().
      PCardinal(PByte(Arg) + 84)^ := $01000001;
    $C0405602:
      begin
        if PCardinal(Arg)^ > 0 then
          Exit(-1);
        PCardinal(PByte(Arg) + 44)^ := RGB24;
      end;
    $C0D05604, $C0D05605:
      begin
        var F := PFormat(PByte(Arg) + 8);
        F.Width := 2;
        F.Height := 2;
        F.PixelFormat := RGB24;
        F.BytesPerLine := 8;
        F.SizeImage := SizeOf(Frame);
      end;
  else
    Result := -1;
  end;
end;

procedure Found(Device: Pointer; Identifier, Title, Description: PChar; IsDefault: Boolean; Context: Pointer); cdecl;
begin
  Assert.IsTrue(IsDefault and (string(Identifier) = '/dev/video-test'), 'Capture device identity');
  Camera := Device;
  Inc(Enumerated);
end;

procedure Received(Device: Pointer; W, H: Integer; Bits, Context: Pointer); cdecl;
begin
  Assert.IsTrue((Device = Camera) and (Context = @Delivered) and (W = 2) and (H = 2), 'Frame dimensions');
  Assert.IsTrue(TThread.CurrentThread.ThreadID = MainThreadID, 'Camera callback thread');
  Assert.IsTrue((PCardinal(Bits)^ = $FFFF0000) and (PCardinal(PByte(Bits) + 8)^ = $FF0000FF), 'RGB stride');
  Assert.IsTrue(FmuxStopVideoCapture(Camera), 'Stop inside callback');
  Inc(Delivered);
end;

procedure TCameraTests.FrameFormat(Index: Integer);
const
  Formats: array[0..11] of Cardinal = (YUYV, UYVY, NV12, NV21, YUV420, YVU420, GREY,
    RGB24, BGR24, BGR32, XBGR32, ABGR32);
var
  Pixels: TArray<Cardinal>;
  Minimum: Integer;
begin
  var F := Default(TCameraFormat);
  F.Width := 2;
  F.Height := 2;
  F.PixelFormat := Formats[Index];
  Assert.IsTrue(FrameLayout(F, Minimum), 'Frame layout');
  var Bytes: TBytes;
  SetLength(Bytes, Minimum);
  FillChar(Bytes[0], Minimum, 128);
  Assert.IsFalse(ConvertFrame(F, Pointer(Bytes), Minimum - 1, Pixels), 'Reject truncated frame');
  Assert.IsTrue(ConvertFrame(F, Pointer(Bytes), Minimum, Pixels), 'Frame decode');
  Assert.AreEqual<NativeInt>(4, Length(Pixels));
  Assert.IsTrue((Pixels[0] shr 24 = 255) and (Pixels[3] = Pixels[0]), 'Opaque uniform pixels');
end;

procedure TCameraTests.InvalidDimensions;
var
  Minimum: Integer;
begin
  var F := Default(TCameraFormat);
  F.PixelFormat := NV12;
  F.Height := 2;
  F.Width := 3;
  Assert.IsTrue(not FrameLayout(F, Minimum), 'Reject odd NV12 width');
  F.Width := 2;
  F.BytesPerLine := 1;
  Assert.IsTrue(not FrameLayout(F, Minimum), 'Reject undersized stride');
  F.BytesPerLine := 0;
  F.Width := 8192;
  F.Height := 8192;
  Assert.IsTrue(not FrameLayout(F, Minimum), 'Reject huge frame before allocation');
end;

procedure TCameraTests.PaddedBgr;
var
  Pixels: TArray<Cardinal>;
begin
  var F := Default(TCameraFormat);
  F.Width := 2;
  F.Height := 2;
  F.BytesPerLine := 8;
  F.PixelFormat := BGR24;
  Assert.IsTrue(ConvertFrame(F, @Frame, SizeOf(Frame), Pixels) and (Pixels[0] = $FF0000FF) and
    (Pixels[2] = $FFFF0000), 'BGR channel order and padded rows');
end;

procedure TCameraTests.MotionJpeg;
var
  Pixels: TArray<Cardinal>;
begin
  var Jpg := TFile.ReadAllBytes(ParamStr(1));
  var F := Default(TCameraFormat);
  F.Width := 256;
  F.Height := 160;
  F.PixelFormat := MJPG;
  F.SizeImage := Length(Jpg);
  Assert.IsTrue(ConvertFrame(F, Pointer(Jpg), Length(Jpg), Pixels) and (Length(Pixels) = 256 * 160), 'JPEG camera frame');
  Assert.IsTrue(not ConvertFrame(F, Pointer(Jpg), 12, Pixels), 'Reject truncated JPEG header');
end;

procedure TCameraTests.StartAndStopCapture;
begin
  FmuxCaptureDeviceEnum(Found, nil);
  Assert.IsTrue((Camera <> nil) and (Enumerated = 1), 'Ignore inaccessible video nodes');
  for var Cycle := 1 to 3 do
  begin
    Assert.IsTrue(FmuxStartVideoCapture(Camera, Received, @Delivered), 'Start capture');
    WaitFor(function: Boolean begin Result := Delivered = Cycle end, 'Frame delivery');
  end;
  Pump(30);
  Assert.IsTrue(Delivered = 3, 'No stale callback after stop');
end;

begin
  TestPaths := ['/dev/missing', '/dev/video-test'];
  TestOpen := FakeOpen;
  TestControl := VideoControl;
  StartChecks;
  RunFixture(TCameraTests);
end.
