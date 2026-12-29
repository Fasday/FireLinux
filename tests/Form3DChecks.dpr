program Form3DChecks;

uses
  System.StartUpCopy, System.Classes, System.SysUtils, System.Types, System.UITypes,
  FMX.Forms, FMX.Forms3D, FMX.Types, FMX.Types3D, FMX.Graphics, FMX.Canvas.GPU,
  FMX.Context.Linux, FMX.Objects, FMX.Platform.Linux, FireLinux.Backend, FireLinux.Desktop,
  FireLinux.Vulkan, FireLinux.VulkanDevice, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TWindow3DTests = class
  public
    [Test]
    procedure PresentationAndResize;
  end;

  [TestFixture]
  TVulkanCanvasTests = class
  public
    [Test]
    procedure PartialUpdates;
  end;

procedure VerifyFrame(Form: TCommonCustomForm; Expected: TAlphaColor);
var
  Data: TBitmapData;
begin
  WaitFor(function: Boolean
    begin
      Result := False;
      var Image := CaptureWindow(Form);
      try
        if (Image = nil) or (Image.Width <> Round(Form.ClientWidth * Form.Handle.Scale)) or
          (Image.Height <> Round(Form.ClientHeight * Form.Handle.Scale)) then
          Exit;
        Assert.IsTrue(Image.Map(TMapAccess.Read, Data), 'Map captured image');
        try
          Result := (Data.GetPixel(10, 10) = Expected) and
            (Data.GetPixel(Image.Width div 2, Image.Height div 2) = Expected) and
            (Data.GetPixel(Image.Width - 10, Image.Height - 10) = Expected);
        finally
          Image.Unmap(Data);
        end;
      finally
        Image.Free;
      end;
    end, 'window frame ' + IntToHex(Expected, 8), 5000);
end;

procedure Animate(Form: TForm3D);
begin
  var W := Form.ClientWidth;
  var H := Form.ClientHeight;
  var Handle := FormToWnd(Form);
  for var I := 1 to 12 do
  begin
    case I of
      3:
        begin
          Driver.SetWindowFullScreen(Handle, True);
          WaitFor(function: Boolean begin Result := Driver.GetWindowFullScreen(Handle) and
            (Form.ClientWidth > W) and (Form.ClientHeight > H) end, '3D fullscreen geometry');
        end;
      7:
        begin
          Driver.SetWindowFullScreen(Handle, False);
          WaitFor(function: Boolean begin Result := not Driver.GetWindowFullScreen(Handle) and
            (Form.ClientWidth = W) and (Form.ClientHeight = H) end, '3D restored geometry');
        end;
      10:
        if not Driver.IsWayland then
        begin
          Form.WindowState := TWindowState.wsMinimized;
          Pump(100);
          Form.WindowState := TWindowState.wsNormal;
        end;
    end;
    Form.Color := TAlphaColor($FF123450 + I * $00050402);
    VerifyFrame(Form, Form.Color);
  end;
end;

procedure TWindow3DTests.PresentationAndResize;
begin
  var Form := TForm3D.CreateNew(nil);
  try
    Form.SetBounds(100, 100, 440, 300);
    Form.Color := $FF183450;
    Form.Show;
    Pump(150);
    if ParamStr(1) = 'vulkan' then
      Assert.IsTrue(Form.Context is TVulkanContext, 'Expected Vulkan')
    else
      Assert.IsTrue(Form.Context is TCustomContextOpenGL, 'Expected OpenGL');
    VerifyFrame(Form, Form.Color);
    Form.SetBounds(100, 100, 560, 380);
    Form.Color := $FF956710;
    VerifyFrame(Form, Form.Color);
    Form.Hide;
    Pump(80);
    Form.Color := $FF233982;
    Form.Show;
    VerifyFrame(Form, Form.Color);
    Animate(Form);
  finally
    Form.Free;
  end;
end;

procedure TestDamage(Form: TForm);
var
  Data: TBitmapData;
begin
  var Marker := TRectangle.Create(Form);
  Marker.SetBounds(32, 32, 80, 48);
  Marker.Stroke.Kind := TBrushKind.None;
  Marker.Fill.Color := $FF120839;
  Marker.Parent := Form;
  var Context := TVulkanContext(TCustomCanvasGpu(Form.Canvas).Context);
  var Previous := VulkanDevice.Counters.PartialFrames;
  for var I := 1 to 5 do
  begin
    var Color := TAlphaColor($FF203040 + I * $00050301);
    Marker.Fill.Color := Color;
    WaitFor(function: Boolean
      begin
        Result := False;
        if Context.WindowReadbackPending then
          Exit;
        var Image := CaptureWindow(Form);
        try
          if Image = nil then
            Exit;
          Assert.IsTrue(Image.Map(TMapAccess.Read, Data), 'Map partial frame');
          try
            var Scale: Single := Form.Handle.Scale;
            Result := Data.GetPixel(Round(60 * Scale), Round(50 * Scale)) = Color;
            Assert.IsTrue(Data.GetPixel(Image.Width - 10, Image.Height - 10) = Form.Fill.Color, 'Undamaged background');
          finally
            Image.Unmap(Data);
          end;
        finally
          Image.Free;
        end;
      end, 'updated marker pixels');
  end;
  Assert.IsTrue(VulkanDevice.Counters.PartialFrames > Previous, 'Partial Vulkan render area');
end;

procedure TVulkanCanvasTests.PartialUpdates;
begin
  var Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(100, 100, 420, 270);
    Form.Fill.Kind := TBrushKind.Solid;
    Form.Fill.Color := $FF739152;
    Form.Show;
    Pump(150);
    Assert.IsTrue(Form.Canvas is TCustomCanvasGpu, 'Expected GPU canvas');
    Assert.IsTrue(TCustomCanvasGpu(Form.Canvas).Context is TVulkanContext, 'Expected Vulkan canvas');
    VerifyFrame(Form, Form.Fill.Color);
    Form.Fill.Color := $FF105479;
    VerifyFrame(Form, Form.Fill.Color);
    TestDamage(Form);
  finally
    Form.Free;
  end;
end;

begin
  StartChecks;
  if ParamStr(1) = 'vulkan' then
    TDUnitX.RegisterTestFixture(TVulkanCanvasTests);
  RunFixture(TWindow3DTests);
end.
