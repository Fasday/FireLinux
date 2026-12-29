program PlatformChecks;

{ Build with the same Linux64 unit paths as Hello. Run on a private display:
  these tests replace the clipboard contents. }

uses
  System.StartUpCopy, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.IOUtils, System.Diagnostics, FMX.Forms, FMX.Types, FMX.Platform, FMX.Platform.Linux,
  FMX.Graphics, FMX.Clipboard, FMX.Menus, FireLinux.Wayland.Platform, FireLinux.Wayland.Native,
  FMX.Surfaces, FMX.Canvas.Linux, FMX.Printer, FMX.Printer.Linux, FMX.Media,
  FMX.WebBrowser, FireLinux.Printing, FireLinux.Backend, FMUX.Api, FireLinux.Api,
  CheckSupport, DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TPlatformTests = class
  public
    [Test]
    procedure VersionAndBitmaps;
    [Test]
    procedure ServicesAndWindows;
  end;

  [TestFixture]
  TDesktopTests = class
  public
    [Test]
    procedure ComponentCompatibility;
    [Test]
    procedure FileDetails;
    [Test]
    procedure ClipboardText;
    [Test]
    procedure ClipboardBinary;
    [Test]
    procedure ClipboardImage;
    [Test]
    procedure PdfExport;
    [Test]
    procedure PrintToFile;
    [Test]
    procedure OptionalComponents;
  end;

procedure TPlatformTests.VersionAndBitmaps;
var
  Version: FireLinux.Api.TFmuxVersionInfo;
  Pixel: Cardinal;
  Bits: Pointer;
  Width, Height: Integer;
begin
  Assert.IsTrue(Assigned(FMUX.Api.FmuxSetVersionInfo) and Assigned(FMUX.Api.IsWayland) and
    Assigned(FMUX.Api.FmuxBitmapCreate) and Assigned(FMUX.Api.FmuxGetBitmapInfo) and
    Assigned(FMUX.Api.FmuxCanvasDrawBitmap) and Assigned(FMUX.Api.FmuxBitmapDestroy), 'FMX callbacks');
  Assert.IsTrue(FMUX.Api.IsWayland() = Driver.IsWayland, 'Picker backend');
  Assert.IsTrue(FireLinux.Api.IsWayland = Driver.IsWayland, 'Public backend');
  LinuxVersionInfo(2, 4, 8);
  var App: IFMXApplicationService;
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXApplicationService, App), 'Application');
  Assert.AreEqual('2.4.8', App.GetVersionString, 'FMX.Forms version callback');
  FireLinux.Api.FmuxGetVersionInfo(Version);
  Assert.IsTrue((Version.Major = 2) and (Version.Minor = 4) and (Version.Build = 8), 'Public version');
  Pixel := $FF123456;
  var Image := FMUX.Api.FmuxBitmapCreate(1, 1, @Pixel);
  try
    FireLinux.Api.FmuxGetBitmapInfo(Image, Width, Height, Bits);
    Assert.IsTrue((Width = 1) and (Height = 1) and (Bits = @Pixel), 'Shared bitmap handle');
  finally
    FireLinux.Api.FmuxBitmapDestroy(Image);
  end;
end;

procedure TDesktopTests.ComponentCompatibility;
begin
  Assert.IsTrue(Assigned(FMUX.Api.FmuxOpenFile) and Assigned(FMUX.Api.FmuxOpenUrl), 'FMUX desktop callbacks');
  Assert.IsTrue(Assigned(FMUX.Api.FmuxGetFileType) and Assigned(FMUX.Api.FmuxGetFileIcon), 'FMUX file callbacks');
  Assert.IsTrue(Assigned(FMUX.Api.FmuxGenKeyDown) and Assigned(FMUX.Api.FmuxGenKeyUp), 'FMUX keyboard callbacks');
  Assert.IsTrue(FMUX.Api.FmuxShiftStateToState([ssShift, ssCtrl, ssCommand]) = $85, 'FMUX shortcut modifiers');
  Assert.IsTrue(FMUX.Api.FmuxShiftStateToState([ssTouch, ssPen, ssHorizontal]) = 0, 'Non-FMUX flags');
  for var Bits := 0 to 255 do
    Assert.IsTrue(FMUX.Api.FmuxShiftStateToState(InputModifiers(Bits)) = Bits, 'FMUX modifier round trip');
  Assert.IsTrue(Assigned(FMUX.Api.FmuxGetFontCount) and Assigned(FMUX.Api.FmuxGetFontName) and
    Assigned(FMUX.Api.FmuxAddCustomFont) and Assigned(FMUX.Api.FmuxAddCustomFontFromData), 'FMUX font callbacks');
  var Count := FMUX.Api.FmuxGetFontCount();
  Assert.IsTrue(Count > 0, 'No font families');
  for var I := 0 to Count - 1 do
  begin
    var Name := string(FMUX.Api.FmuxGetFontName(I));
    Assert.IsTrue((Name <> '') and (Name = string(FireLinux.Api.FmuxGetFontName(I))), 'Shared font family list');
  end;
  Assert.IsTrue(FMUX.Api.FmuxGetFontName(Count) = nil, 'Font family bounds');
  Assert.IsTrue(FMUX.Api.FmuxAddCustomFont(nil) = 0, 'Empty font path');
  Assert.IsTrue(FMUX.Api.FmuxAddCustomFontFromData(nil, 0) = 0, 'Empty font data');
end;

procedure TDesktopTests.FileDetails;
var
  Width, Height: Integer;
  Bits: Pointer;
begin
  var FileName := TPath.GetTempFileName;
  TFile.WriteAllBytes(FileName, nil);
  try
    Assert.IsTrue(string(FMUX.Api.FmuxGetFileType(PChar(FileName))) = 'text/plain', 'Empty file MIME type');
    Assert.IsTrue(FMUX.Api.FmuxGetFileIcon(PChar(FileName), 0) = nil, 'Invalid icon size');
    var Icon := FMUX.Api.FmuxGetFileIcon(PChar(FileName), 32);
    // Headless systems may have no icon theme installed.
    if Icon = nil then
      Exit;
    try
      FMUX.Api.FmuxGetBitmapInfo(Icon, Width, Height, Bits);
      Assert.IsTrue((Width = 32) and (Height = 32) and (Bits <> nil), 'File icon bitmap');
    finally
      FMUX.Api.FmuxBitmapDestroy(Icon);
    end;
  finally
    TFile.Delete(FileName);
  end;
end;

procedure TestWaylandRemap(Form: TForm);
var
  Native: IFireLinuxNativeWindow;
  Window: TWlWindow;

  procedure WaitForFrame;
  begin
    var Watch := TStopwatch.StartNew;
    while not Window.Mapped and (Watch.ElapsedMilliseconds < 3000) do
      Application.HandleMessage;
    Assert.IsTrue(Window.Mapped and (Window.Surface <> nil), 'Wayland window did not remap');
  end;

begin
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFireLinuxNativeWindow, Native), 'Native window service');
  var Handle := Form.Handle;
  Window := TWlWindow(FormToWnd(Form));
  WaitForFrame;
  var Bounds := Form.Bounds;
  var Csd := Window.Csd;
  for var I := 1 to 3 do
  begin
    var Previous := Window.Surface;
    if I = 2 then
      Form.Close
    else
      Form.Hide;
    Assert.IsTrue((Form.Handle = Handle) and not Window.Mapped and (Window.XdgSurface = nil), 'Unmapped window');
    if Window.Display.IsWSLg then
      Assert.IsTrue(Window.Surface = nil, 'WSLg retained the hidden surface')
    else
      Assert.IsTrue(Window.Surface = Previous, 'Surface changed on a non-WSLg compositor');
    Assert.IsTrue((Form.Bounds = Bounds) and (Window.Csd = Csd), 'Hidden window geometry');
    Form.Show;
    WaitForFrame;
    Assert.IsTrue((Form.Handle = Handle) and (Form.Bounds = Bounds) and (Window.Csd = Csd), 'Remapped window geometry');
  end;

  // An active presenter owns the surface even if it did not query the native service yet.
  var Surface := Window.Surface;
  Native.SetExternalPresentation(Handle, True);
  Form.Hide;
  Assert.IsTrue(Window.Surface = Surface, 'External presentation surface was destroyed');
  Native.SetExternalPresentation(Handle, False);
  Form.Show;
  WaitForFrame;
  Form.Hide;
  // A client may first ask for the surface while hidden, before it creates a swapchain.
  var Published := Native.GetWaylandSurface(Handle);
  Assert.IsTrue(Published <> nil, 'No native surface for the hidden handle');
  Form.Show;
  WaitForFrame;
  Form.Hide;
  Assert.IsTrue(Window.Surface = Published, 'Published surface changed on hide');
  Form.Show;
  WaitForFrame;
  Assert.IsTrue(Native.GetWaylandSurface(Handle) = Published, 'Published surface changed on remap');
end;

procedure TPlatformTests.ServicesAndWindows;
var
  Displays: IFMXMultiDisplayService;
  Windows: IFMXWindowService;
begin
  Assert.IsTrue(Driver <> nil, 'No FireLinux display driver');
  var Services := TPlatformServices.Current;
  Assert.IsTrue(Services.SupportsPlatformService(IFMXMultiDisplayService, Displays), 'Displays');
  Assert.IsTrue((Displays.GetDisplayCount > 0) and Displays.GetDisplay(0).Primary, 'Primary output');
  Assert.IsTrue(Services.SupportsPlatformService(IFMXWindowService, Windows), 'Windows');
  Assert.IsTrue(Services.SupportsPlatformService(IFMXTextService), 'Text input');
  Assert.IsTrue(Services.SupportsPlatformService(IFMXMenuService), 'Menus');
  Assert.IsTrue(Services.SupportsPlatformService(IFMXDialogServiceSync), 'Synchronous dialogs');
  Assert.IsTrue(Services.SupportsPlatformService(IFMXDialogServiceAsync), 'Asynchronous dialogs');
  var Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(30, 40, 320, 220);
    Form.Show;
    Application.ProcessMessages;
    Assert.IsTrue(Windows.FindForm(Form.Handle) = Form, 'Window owner');
    var P := PointF(35, 42);
    Assert.IsTrue(Form.ScreenToClient(Form.ClientToScreen(P)) = P, 'Client coordinates');
    Assert.IsTrue(Form.Handle.Scale > 0, 'Window scale');
    if Driver.IsWayland then
      TestWaylandRemap(Form)
    else
    begin
      Form.Hide;
      Form.Show;
      Application.ProcessMessages;
    end;
  finally
    Form.Free;
  end;
end;

function ClipboardService: IFMXExtendedClipboardService;
begin
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXExtendedClipboardService, Result), 'Clipboard');
end;

procedure TDesktopTests.ClipboardText;
begin
  var Clipboard := ClipboardService;
  Clipboard.SetText('FireLinux ✓');
  Assert.IsTrue(Clipboard.HasText);
  Assert.AreEqual('FireLinux ✓', Clipboard.GetText, 'UTF-8 clipboard');
end;

procedure TDesktopTests.ClipboardBinary;
const
  Mime = 'application/x-firelinux-check';
begin
  var Clipboard := ClipboardService;
  Clipboard.RegisterCustomFormat(Mime);
  var Stream := TMemoryStream.Create;
  try
    var Value: Cardinal := $A10000B2;
    Stream.WriteBuffer(Value, SizeOf(Value));
    Stream.Position := 0;
    Clipboard.SetCustomFormat(Mime, Stream);
    Stream.Clear;
    Assert.IsTrue(Clipboard.GetCustomFormat(Mime, Stream), 'Custom format');
    Assert.IsTrue((Stream.Size = SizeOf(Value)) and (PCardinal(Stream.Memory)^ = Value), 'Binary clipboard');
  finally
    Stream.Free;
    Clipboard.UnregisterCustomFormat(Mime);
  end;
end;

procedure TDesktopTests.ClipboardImage;
begin
  var Clipboard := ClipboardService;
  var Image := TBitmapSurface.Create;
  try
    Image.SetSize(3, 5, TPixelFormat.BGRA);
    Image.Clear($FF22BB77);
    Clipboard.SetImage(Image);
    var Copy := Clipboard.GetImage;
    try
      Assert.IsTrue((Copy <> nil) and (Copy.Width = 3) and (Copy.Height = 5) and
        (PCardinal(Copy.Bits)^ = PCardinal(Image.Bits)^), 'Image clipboard');
    finally
      Copy.Free;
    end;
  finally
    Image.Free;
  end;
end;

procedure TDesktopTests.PdfExport;
var
  Output: TStream;
begin
  Output := TMemoryStream.Create;
  try
    var PDF := TLinuxCanvas.CreatePDF(Output, 300, 240);
    try
      Assert.IsTrue(PDF.BeginScene, 'PDF scene');
      try
        PDF.FillRect(RectF(10, 10, 50, 50), 0, 0, [], 1);
        PDF.NewPage;
        PDF.FillText(RectF(10, 20, 200, 80), 'Page 2', False, 1, [], TTextAlign.Leading);
      finally
        PDF.EndScene;
      end;
    finally
      PDF.Free;
    end;
    Assert.IsTrue(Output.Size > 500, 'Direct PDF export');
  finally
    Output.Free;
  end;
end;

procedure TDesktopTests.PrintToFile;
begin
  Assert.IsTrue((Printer.Count > 0) and (Printer.Printers[0] is TLinuxPrinterDevice), 'Print to file');
  Printer.ActivePrinter := Printer.Printers[0];
  Assert.IsTrue(Printer.ActivePrinter.Title = 'Print to File', 'Refusing to submit to a printer');
  Printer.Orientation := TPrinterOrientation.poLandscape;
  Assert.IsTrue(Printer.PageWidth > Printer.PageHeight, 'Landscape page');
  var Name := TPath.GetTempFileName;
  try
    SetPrintOutputFile(Name);
    Printer.BeginDoc;
    try
      Printer.Canvas.FillRect(RectF(0, 0, 100, 100), 0, 0, [], 1);
      Printer.NewPage;
      Printer.Canvas.FillRect(RectF(0, 0, 200, 200), 0, 0, [], 1);
    finally
      Printer.EndDoc;
    end;
    Assert.IsTrue(LastPrintError = '', LastPrintError);
    Assert.IsTrue(TEncoding.ASCII.GetString(TFile.ReadAllBytes(Name), 0, 5) = '%PDF-', 'Spool file');
  finally
    TFile.Delete(Name);
  end;
end;

procedure TDesktopTests.OptionalComponents;
begin
  var Owner := TComponent.Create(nil);
  try
    var Player := TMediaPlayer.Create(Owner);
    Player.FileName := '/nonexistent/firelinux-test.mp4';
    Assert.IsTrue(Player.State = TMediaState.Unavailable, 'Media placeholder');
    var Browser := TWebBrowser.Create(Owner);
    Browser.Navigate('about:blank');
    Assert.IsTrue(not Browser.CanGoBack, 'Browser placeholder');
    Assert.IsTrue(TCaptureDeviceManager.Current <> nil, 'Capture devices');
  finally
    Owner.Free;
  end;
end;

begin
  StartChecks;
  if ParamStr(1) = '--wayland-remap' then
    Assert.IsTrue(Driver.IsWayland, 'The remap check requires Wayland')
  else
  begin
    RequirePrivateDisplay;
    TDUnitX.RegisterTestFixture(TDesktopTests);
  end;
  RunFixture(TPlatformTests);
end.
