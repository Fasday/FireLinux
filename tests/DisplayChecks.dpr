program DisplayChecks;

uses
  System.StartUpCopy, System.Classes, System.SysUtils, System.Types, System.Math, FMX.Types,
  FMX.Forms, FMX.Platform, FireLinux.Backend, FireLinux.X11.RandR, FireLinux.Desktop, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TDisplayTests = class
  public
    [Test]
    procedure MixedScales;
    [Test]
    procedure ScreenMetrics;
  end;

  [TestFixture]
  TRandRTests = class
  public
    [Test]
    procedure LiveResize;
  end;

procedure TDisplayTests.MixedScales;
var
  Logical: TXMonitors;
  Scale: TArray<Single>;
begin
  // The runner supplies scale overrides by output name, independent of host DPI.
  LogicalLayout([Rect(0, 0, 1920, 1080), Rect(-2560, 0, 0, 1440), Rect(0, -900, 1200, 0),
    Rect(1920, 0, 3520, 900)], ['MAIN', 'LEFT', 'ABOVE', 'INVALID'], 1, Logical, Scale);
  Assert.IsTrue((Scale[1] = 2) and (Scale[2] = 1.5) and (Scale[3] = 1), 'Per-output scales and invalid override');
  Assert.IsTrue(Logical[1] = Rect(-1280, 0, 0, 720), 'Left output without a gap');
  Assert.IsTrue(Logical[2] = Rect(0, -600, 800, 0), 'Fractional output above the primary');
  Assert.IsTrue(MonitorForRect(Logical, Rect(-800, 50, 20, 200)) = 1, 'Largest overlap');
  Assert.IsTrue(MonitorForRect(Logical, Rect(-1700, 0, -1650, 80)) = 1, 'Nearest output off screen');
  Assert.IsTrue(MonitorForRect(Logical, Rect(100, -500, 300, -100)) = 2, 'Negative Y');
end;

procedure TDisplayTests.ScreenMetrics;
var
  Screens: IFMXMultiDisplayService;
  Metrics: IFMXDeviceMetricsService;
  ScreenService: IFMXScreenService;

  procedure WaitForOutput(Form: TForm; Index, Scale: Integer);
  begin
    WaitFor(function: Boolean
      begin
        Result := (Screens.DisplayFromWindow(Form.Handle).Index = Index) and (Form.Handle.Scale = Scale);
        if not Result then
          Exit;
        var Image := CaptureWindow(Form);
        try
          Result := (Image <> nil) and (Image.Width = Form.ClientWidth * Scale) and
            (Image.Height = Form.ClientHeight * Scale);
        finally
          Image.Free;
        end;
      end, 'monitor index, scale and captured pixels at ' + IntToStr(Scale) + 'x');
  end;

begin
  var Services := TPlatformServices.Current;
  Assert.IsTrue(Services.SupportsPlatformService(IFMXMultiDisplayService, Screens), 'Multi-display service');
  Assert.IsTrue(Services.SupportsPlatformService(IFMXDeviceMetricsService, Metrics), 'Metrics service');
  Assert.IsTrue(Services.SupportsPlatformService(IFMXScreenService, ScreenService), 'Screen service');
  var First := Screens.GetDisplay(0);
  Assert.IsTrue(First.Primary and (First.Scale > 0) and not First.Bounds.IsEmpty, 'Primary output');
  var Expected := StrToFloat(ParamStr(1), TFormatSettings.Invariant);
  Assert.IsTrue(SameValue(First.Scale, Expected, 0.001), 'Unexpected primary scale: ' + First.Scale.ToString);
  Assert.IsTrue(SameValue(ScreenService.GetScreenScale, First.Scale), 'Primary scale');
  Assert.IsTrue(Metrics.GetDisplayMetrics.PhysicalScreenSize = First.PhysicalBounds.Size, 'Physical display metrics');
  for var I := 0 to Screens.GetDisplayCount - 1 do
  begin
    var D := Screens.GetDisplay(I);
    Assert.IsTrue(D.Index = I, 'Contiguous display index');
    Assert.IsTrue(Screens.GetDesktopRect.Contains(D.Bounds), 'Logical desktop union');
    Assert.IsTrue(Screens.GetPhysicalDesktopRect.Contains(D.PhysicalBounds), 'Physical desktop union');
    Assert.IsTrue(Screens.DisplayFromPoint(nil, D.Bounds.CenterPoint.Round).Id = D.Id, 'Display from logical coordinates');
  end;
  var Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(75, 50, 420, 230);
    Form.Show;
    Pump(150);
    Assert.IsTrue(SameValue(Form.Handle.Scale, Expected, 0.001), 'Form scale');
    Assert.IsTrue(Screens.DisplayFromWindow(Form.Handle).Index = 0, 'Primary form monitor');
    for var P in TArray<TPointF>.Create(PointF(-2, -1), PointF(0, 0), PointF(80, 55)) do
      Assert.IsTrue(Form.ScreenToClient(Form.ClientToScreen(P)).Distance(P) < 0.01, 'Coordinate round-trip');
    if ParamStr(2) = 'layout' then
    begin
      Assert.IsTrue(Screens.GetDisplayCount = 2, 'Two Wayland outputs');
      Assert.IsTrue(Screens.GetDisplay(1).Bounds = RectF(-960, 0, 0, 540), 'Second logical output');
      var Size := Form.Bounds.Size;
      WaitForOutput(Form, 0, 1);
      System.Writeln('ready');
      Flush(Output);
      WaitForOutput(Form, 1, 2);
      Assert.IsTrue(Form.Bounds.Size = Size, 'Logical size on 2x monitor');
      System.Writeln('scaled');
      Flush(Output);
      WaitFor(function: Boolean begin Result := Screens.GetDisplayCount = 1 end, 'monitor removal');
      WaitForOutput(Form, 0, 1);
      Assert.IsTrue(Form.Bounds.Size = Size, 'Logical size after hot unplug');
      Assert.IsTrue(Screens.GetDesktopRect = First.Bounds, 'Desktop after hot unplug');
    end;
  finally
    Form.Free;
  end;
end;

procedure TRandRTests.LiveResize;
var
  Service: IFMXMultiDisplayService;
begin
  Assert.IsTrue(TPlatformServices.Current.SupportsPlatformService(IFMXMultiDisplayService, Service), 'Screen service');
  var Before := Driver.GetScreenSize;
  System.Writeln('ready');
  Flush(Output);
  WaitFor(function: Boolean begin Result := Driver.GetScreenSize <> Before end, 'RandR change', 5000);
  var Size := Driver.GetScreenSize;
  Assert.IsTrue((Service.GetDisplay(0).Bounds.Width = Size.X) and (Service.GetWorkAreaRect.Height = Size.Y), 'Live root geometry');
  System.Writeln('screen changed ', Round(Size.X), 'x', Round(Size.Y));
end;

begin
  StartChecks;
  if ParamStr(1) = 'screen-watch' then
    RunFixture(TRandRTests)
  else
    RunFixture(TDisplayTests);
end.
