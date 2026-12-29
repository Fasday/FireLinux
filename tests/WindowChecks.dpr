program WindowChecks;

uses
  System.SysUtils, System.Types, System.Diagnostics, FireLinux.Wayland.Platform, FireLinux.RasterFrame,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TWaylandFrameTests = class
  private
    Display: TWlDisplay;
  public
    [SetupFixture]
    procedure Connect;
    [TearDownFixture]
    procedure Disconnect;
    [TestCase('None_NoButtons', '0,0')]
    [TestCase('None_Minimize', '0,1')]
    [TestCase('None_Maximize', '0,2')]
    [TestCase('None_Both', '0,3')]
    [TestCase('Single_NoButtons', '1,0')]
    [TestCase('Single_Minimize', '1,1')]
    [TestCase('Single_Maximize', '1,2')]
    [TestCase('Single_Both', '1,3')]
    [TestCase('Sizeable_NoButtons', '2,0')]
    [TestCase('Sizeable_Minimize', '2,1')]
    [TestCase('Sizeable_Maximize', '2,2')]
    [TestCase('Sizeable_Both', '2,3')]
    [TestCase('ToolWindow_NoButtons', '3,0')]
    [TestCase('ToolWindow_Minimize', '3,1')]
    [TestCase('ToolWindow_Maximize', '3,2')]
    [TestCase('ToolWindow_Both', '3,3')]
    [TestCase('SizeToolWin_NoButtons', '4,0')]
    [TestCase('SizeToolWin_Minimize', '4,1')]
    [TestCase('SizeToolWin_Maximize', '4,2')]
    [TestCase('SizeToolWin_Both', '4,3')]
    procedure ConfigureAndRemap(Style, Buttons: Integer);
  end;

  TWindow = class(TWlWindow)
  public
    function HasButton(const Part: TWlDecoPart): Boolean;
    function Hit(const X, Y: Single): TWlDecoPart;
  protected
    procedure DoPaint(const Frame: PRasterFrame; const Dirty: TRectF); override;
  end;

function TWindow.HasButton(const Part: TWlDecoPart): Boolean;
begin Result := ButtonVisible(Part); end;

function TWindow.Hit(const X, Y: Single): TWlDecoPart;
begin Result := DecoPartAt(X, Y); end;

procedure TWindow.DoPaint(const Frame: PRasterFrame; const Dirty: TRectF);
begin
  FillChar(Frame.Bits^, Frame.Stride * Frame.Height, $FF);
  Frame.Drawn := True;
end;

procedure TWaylandFrameTests.Connect;
begin
  Display := WlConnect;
end;

procedure TWaylandFrameTests.Disconnect;
begin
  WlDisconnect;
end;

procedure TWaylandFrameTests.ConfigureAndRemap(Style, Buttons: Integer);
var
  W: TWindow;
  Icon: TArray<Cardinal>;

  procedure Pump;
  begin
    var Watch := TStopwatch.StartNew;
    while Watch.ElapsedMilliseconds < 50 do
      Display.ProcessEvents(5);
  end;
begin
  Icon := [$FFFF0000, $FF00FF00, $FF0000FF, $FFFFFFFF];
  W := TWindow.Create(Display, TWlWindowKind.Toplevel, False);
  try
    W.ConfigureFrame(Style = 0, Style in [2,4], Style in [3,4],
      Buttons <> 0, Buttons in [1,3], Buttons in [2,3]);
    W.SetBounds(10,20,320,200);
    W.SetTitle(Format('style=%d buttons=%d Заголовок', [Style, Buttons]));
    W.SetAppId('org.firelinux.WindowChecks');
    W.SetSizeConstraints(100,80,500,400);
    W.SetIcon(Icon,2);
    W.Show;
    Pump;
    Assert.IsTrue(W.Mapped, 'Window was mapped');
    Assert.IsTrue((W.Width = 320) and (W.Height + W.DecorationInsets.Top + W.DecorationInsets.Bottom = 240),
      'Independent zero configure dimension and outer height');
    Assert.IsTrue(W.Csd = (Style <> 0), 'Client decorations for framed windows');
    if Style = 0 then Assert.IsTrue(W.DecorationInsets.Top = 0, 'Borderless insets');
    Assert.IsTrue(W.HasButton(TWlDecoPart.Close) = (Buttons <> 0), 'System menu controls close');
    Assert.IsTrue(W.HasButton(TWlDecoPart.Maximize) = ((Style = 2) and (Buttons in [2,3])),
      'Maximize requires sizeable regular frame');
    Assert.IsTrue(W.HasButton(TWlDecoPart.Minimize) = ((Style in [0,1,2]) and
      (Buttons in [1,3]) and (GetEnvironmentVariable('FMX_TEST_WM_MODE') = 'old')),
      'Unavailable minimize is hidden');
    if W.Csd then
    begin
      if Buttons <> 0 then
        Assert.IsTrue(W.Hit(W.Width + W.DecorationInsets.Left - 2, 10) = TWlDecoPart.Close, 'Close hit area')
      else
        Assert.IsTrue(W.Hit(W.Width + W.DecorationInsets.Left - 2, 10) = TWlDecoPart.Title, 'Hidden close hit area');
      if Style in [1,3] then
        Assert.IsTrue(W.Hit(1,100) = TWlDecoPart.None, 'Fixed border cannot resize');
      if Style in [2,4] then
        Assert.IsTrue(W.Hit(1,100) = TWlDecoPart.Left, 'Sizeable border can resize');
    end;
    W.SetTitle(Format('updated=%d,%d 你好', [Style, Buttons]));
    W.SetSize(340,220);
    W.SetSizeConstraints(0,0,0,0);
    W.SetIcon(nil,0);
    W.InvalidateAll;
    Pump;
    W.Hide;
    W.Show;
    Pump;
    Assert.IsTrue(W.Mapped, 'Window remapped');
  finally W.Free; end;
  Display.Flush;
end;

begin
  RunFixture(TWaylandFrameTests);
end.
