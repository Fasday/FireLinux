program SceneChecks;

uses
  System.StartUpCopy, System.Classes, System.SysUtils, System.Types, System.UITypes, System.IOUtils,
  FMX.Forms, FMX.Types, FMX.Graphics, FMX.Styles, FMX.StdCtrls, FMX.Objects, FMX.Controls,
  {$IFDEF FIRELINUX_TEST_SKIA}
  FMX.Skia,
  {$ENDIF}
  FMX.Canvas.GPU, FireLinux.Vulkan, FireLinux.Desktop, FireLinux.Api, CheckSupport,
  DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TFontTests = class
  public
    [Test]
    procedure RegisterAndRender;
  end;

  [TestFixture]
  TStyleTests = class
  public
    [Test]
    procedure ChangeWhileVisible;
  end;

  [TestFixture]
  TSceneTests = class
  private
    FPainted: Boolean;
    procedure Painted(Sender: TObject; Canvas: TCanvas; const Dirty: TRectF);
  public
    [Test]
    procedure TransparentWindow;
  end;

procedure TFontTests.RegisterAndRender;
begin
  var Family := FmuxAddCustomFont(PChar(ParamStr(2)));
  Assert.IsTrue(Family < 0, 'Font from file');
  var Name := string(FmuxGetFontName(Family));
  Assert.IsTrue(Name <> '', 'Registered font name');
  var Bytes := TFile.ReadAllBytes(ParamStr(3));
  var Other := FmuxAddCustomFontFromData(Pointer(Bytes), Length(Bytes));
  Assert.IsTrue((Other < 0) and (Other <> Family), 'Distinct memory font family');
  Assert.IsTrue(FmuxAddCustomFontFromData(Pointer(Bytes), Length(Bytes)) = 0, 'Reject duplicate font bytes');
  Bytes := nil;
  Assert.IsTrue((string(FmuxGetFontName(Family)) = Name) and (string(FmuxGetFontName(Other)) <> ''), 'Stable font handles');
  var Bitmap := TBitmap.Create(600, 140);
  try
    Assert.IsTrue(Bitmap.Canvas.BeginScene, 'Text scene');
    try
      Bitmap.Canvas.Clear(0);
      Bitmap.Canvas.Font.Family := string(FmuxGetFontName(Other));
      Bitmap.Canvas.Font.Size := 28;
      Bitmap.Canvas.Fill.Color := TAlphaColors.Black;
      Bitmap.Canvas.FillText(Bitmap.BoundsF, 'العربية שלום 😀 你好', False, 1, [TFillTextFlag.RightToLeft],
        TTextAlign.Center, TTextAlign.Center);
    finally
      Bitmap.Canvas.EndScene;
    end;
    var Data: TBitmapData;
    Assert.IsTrue(Bitmap.Map(TMapAccess.Read, Data), 'Map text');
    try
      var Ink := 0;
      for var Y := 0 to Bitmap.Height - 1 do
        for var X := 0 to Bitmap.Width - 1 do
          if Data.GetPixel(X, Y) shr 24 > 80 then
            Inc(Ink);
      Assert.IsTrue(Ink > 250, 'Empty RTL text');
    finally
      Bitmap.Unmap(Data);
    end;
  finally
    Bitmap.Free;
  end;
end;

procedure TStyleTests.ChangeWhileVisible;
var
  Data: TBitmapData;
begin
  var Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(100, 100, 420, 220);
    var Button := TButton.Create(Form);
    Button.Parent := Form;
    Button.SetBounds(40, 35, 260, 80);
    Button.Text := 'Theme — смена';
    Form.Show;
    Pump(200);
    var Previous: TArray<TAlphaColor>;
    SetLength(Previous, 260 * 80);
    for var I := 2 to 4 do
    begin
      Assert.IsTrue(TStyleManager.SetStyleFromFile(ParamStr(2 + I mod 2)), 'Load FMX style');
      Pump(400);
      var Image := CaptureWindow(Form);
      try
        Assert.IsTrue((Image <> nil) and Image.Map(TMapAccess.Read, Data), 'Capture styled form');
        try
          var Changed := 0;
          for var J := 0 to High(Previous) do
          begin
            var Color := Data.GetPixel(40 + J mod 260, 35 + J div 260);
            if Color <> Previous[J] then
              Inc(Changed);
            Previous[J] := Color;
          end;
          Assert.IsTrue((Changed > 1000) and (Button.Text = 'Theme — смена'), 'Style did not repaint or lost text');
        finally
          Image.Unmap(Data);
        end;
      finally
        Image.Free;
      end;
    end;
  finally
    Form.Free;
  end;
end;

procedure TSceneTests.Painted(Sender: TObject; Canvas: TCanvas; const Dirty: TRectF);
begin
  FPainted := True;
end;

procedure TSceneTests.TransparentWindow;
var
  Data: TBitmapData;
  Form: TForm;

  function Box(X, Y: Single; Color: TAlphaColor): TRectangle;
  begin
    Result := TRectangle.Create(Form);
    Result.SetBounds(X, Y, 160, 100);
    Result.Stroke.Kind := TBrushKind.None;
    Result.Fill.Color := Color;
    Result.XRadius := 24;
    Result.YRadius := 24;
    Result.Parent := Form;
  end;

begin
  Form := TForm.CreateNew(nil);
  try
    Form.Transparency := True;
    Form.BorderStyle := TFmxFormBorderStyle.None;
    Form.SetBounds(40, 40, 320, 220);
    Form.Fill.Kind := TBrushKind.None;
    Box(55, 55, $80000000);
    var Panel := Box(40, 40, $FF2875B4);
    Form.OnPaint := Painted;
    Form.Show;
    System.Writeln('Renderer: ', Form.Canvas.ClassName);
    for var I := 1 to 3 do
    begin
      if I > 1 then
        FPainted := False;
      if I = 2 then
        Panel.Fill.Color := $FF456A39
      else if I = 3 then
      begin
        Form.Hide;
        Form.Show;
      end;
      // Vulkan can finish the first paint before its asynchronous readback reaches the client surface.
      WaitFor(function: Boolean
        begin
          Result := FPainted;
          if Result and (Form.Canvas is TCustomCanvasGpu) then
          begin
            var Context := TCustomCanvasGpu(Form.Canvas).Context;
            if Context is TVulkanContext then
              Result := not TVulkanContext(Context).WindowReadbackPending;
          end;
        end, 'Completed transparent frame ' + I.ToString, 5000);
      var Image := CaptureWindow(Form);
      try
        Assert.IsTrue((Image <> nil) and (Image.Width = 320) and (Image.Height = 220), 'Capture dimensions');
        Assert.IsTrue(Image.Map(TMapAccess.Read, Data), 'Capture pixels');
        try
          var Errors := 0;
          for var Y := 0 to 219 do
            for var X := 0 to 319 do
            begin
              var Pixel := Data.GetPixel(X, Y);
              var Alpha := Integer(Pixel shr 24);
              // Compare the unambiguous regions of the reference scene, excluding antialiased edges.
              if ((X < 38) or (Y < 38) or (X > 217) or (Y > 157) or ((X < 45) and (Y < 45))) and (Alpha <> 0) then
                Inc(Errors);
              if (X >= 66) and (X <= 172) and (Y >= 43) and (Y <= 137) and (Pixel <> Panel.Fill.Color) then
                Inc(Errors);
              if (X >= 83) and (X <= 185) and (Y >= 142) and (Y <= 152) and (Abs(Alpha - 128) > 1) then
                Inc(Errors);
            end;
          Assert.IsTrue(Errors = 0, 'Unexpected transparent, rounded or shadow pixels: ' + IntToStr(Errors));
        finally
          Image.Unmap(Data);
        end;
        if ParamStr(2) <> '' then
          Image.SaveToFile(ParamStr(2));
      finally
        Image.Free;
      end;
    end;
  finally
    Form.Free;
  end;
end;

begin
  {$IFDEF FIRELINUX_TEST_SKIA}
  GlobalUseSkia := ParamStr(1) = 'skia';
  {$ENDIF}
  StartChecks;
  RequirePrivateDisplay;
  if ParamStr(1) = 'fonts' then
    RunFixture(TFontTests)
  else if ParamStr(1) = 'styles' then
    RunFixture(TStyleTests)
  else
    RunFixture(TSceneTests);
end.
