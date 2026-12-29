program OpenGLChecks;

uses
  System.StartUpCopy, System.SysUtils, System.Types, System.UITypes, System.Classes,
  FMX.Forms, FMX.Types, FMX.Types3D, FMX.Graphics, Linuxapi.OpenGL,
  FireLinux.OpenGL, FireLinux.Vulkan, FMX.Context.Linux,
  HelloMain,
  HelloWindow,
  CheckSupport, DUnitX.TestFramework, CheckRunner;

type
  [TestFixture]
  TOpenGLTests = class
  public
    [SetupFixture]
    procedure SelectRenderer;
    [Test]
    procedure RenderTarget;
    [Test]
    procedure SharedTextures;
    [Test]
    procedure Viewport;
  end;

procedure TOpenGLTests.SharedTextures;
var
  Main: Pointer;
  Texture: Cardinal;
  Worker: TThread;
  WorkerError: string;
  SharedTexture: Boolean;
begin
  Main := CreateSharedOpenGLContext;
  Assert.IsTrue(Main <> nil, 'shared desktop OpenGL context');
  System.Writeln('OpenGL: ', string(PAnsiChar(glGetString(GL_VERSION))));
  glGenTextures(1, @Texture);
  glBindTexture(GL_TEXTURE_2D, Texture);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 2, 2, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil);
  glFinish;
  SharedTexture := False;
  Worker := TThread.CreateAnonymousThread(
    procedure
    begin
      try
        MakeOpenGLContextCurrent(CreateThreadOpenGLContext);
        SharedTexture := glIsTexture(Texture) <> 0;
        MakeOpenGLContextCurrent(nil);
      except on E: Exception do WorkerError := E.Message; end;
    end);
  Worker.FreeOnTerminate := False;
  try
    Worker.Start;
    Worker.WaitFor;
  finally
    Worker.Free;
  end;
  MakeOpenGLContextCurrent(Main);
  glDeleteTextures(1, @Texture);
  Assert.IsTrue(WorkerError = '', 'worker context: ' + WorkerError);
  Assert.IsTrue(SharedTexture, 'textures shared between main and worker contexts');
end;

procedure TOpenGLTests.RenderTarget;
var
  Texture: TTexture;
  Context: TContext3D;
  Pixels: array[0..1023] of Cardinal;
begin
  Assert.IsTrue(TContextManager.DefaultContextClass = TCustomContextOpenGL, 'OpenGL context selected');
  Texture := TTexture.Create;
  try
    Texture.Style := [TTextureStyle.RenderTarget];
    Texture.SetSize(32, 32);
    Context := TContextManager.CreateFromTexture(Texture, TMultisample.None, True);
    try
      Assert.IsTrue(Context.BeginScene, 'FBO with depth/stencil');
      try
        Context.Clear([TClearTarget.Color, TClearTarget.Depth, TClearTarget.Stencil],
          $FF336699, 1, 0);
      finally Context.EndScene; end;
      Context.CopyToBits(@Pixels[0], 32 * 4, Rect(0, 0, 32, 32));
      Assert.IsTrue((Pixels[0] = $FF336699) and (Pixels[1023] = $FF336699),
        'BGRA readback matches clear color');
    finally Context.Free; end;
  finally Texture.Free; end;
end;

procedure TOpenGLTests.Viewport;
var
  Form: THelloForm;
  Before, After: TBitmap;
  A, B: TBitmapData;
  Changed, Shapes, X, Y: Integer;

  procedure Capture(Bitmap: TBitmap);
  begin
    Bitmap.SetSize(Round(Form.Viewport3D1.Width), Round(Form.Viewport3D1.Height));
    Assert.IsTrue(Bitmap.Canvas.BeginScene, 'Cairo capture');
    try Form.Viewport3D1.PaintTo(Bitmap.Canvas, Bitmap.BoundsF);
    finally Bitmap.Canvas.EndScene; end;
  end;

begin
  Form := THelloForm.Create(nil);
  Before := TBitmap.Create;
  After := TBitmap.Create;
  try
    Form.SceneSpin.IsChecked := False;
    Form.DemoTabs.ActiveTab := Form.TabItem3D;
    Form.Show;
    for X := 1 to 20 do begin Application.ProcessMessages; TThread.Sleep(10); end;
    Capture(Before);
    Assert.IsTrue(Form.Viewport3D1.Context <> nil, 'real TViewport3D creates context');
    Form.SceneCube.RotationAngle.Y := Form.SceneCube.RotationAngle.Y + 65;
    Capture(After);
    Assert.IsTrue(Before.Map(TMapAccess.Read, A), 'first frame map');
    try
      Assert.IsTrue(After.Map(TMapAccess.Read, B), 'second frame map');
      try
        Changed := 0; Shapes := 0;
        for Y := 0 to Before.Height - 1 do
          for X := 0 to Before.Width - 1 do
          begin
            if A.GetPixel(X, Y) <> $FF192331 then Inc(Shapes);
            if A.GetPixel(X, Y) <> B.GetPixel(X, Y) then Inc(Changed);
          end;
        Assert.IsTrue(Shapes > 1000, 'lit meshes rendered through Cairo readback');
        Assert.IsTrue(Changed > 100, 'rotation changes actual rendered pixels');
      finally After.Unmap(B); end;
    finally Before.Unmap(A); end;
    Form.Viewport3D1.Multisample := TMultisample.None;
    Form.ClientWidth := 760;
    Application.ProcessMessages;
    Capture(After);
    Assert.IsTrue(After.Width = Round(Form.Viewport3D1.Width), 'resize and MSAA recreation');
    Form.Viewport3D1.Multisample := TMultisample.FourSamples;
    Capture(After);
    Assert.IsTrue(Form.Viewport3D1.Context.BeginScene, 'restored multisample context');
    Form.Viewport3D1.Context.EndScene;
  finally
    After.Free; Before.Free; Form.Free;
  end;
end;

procedure TOpenGLTests.SelectRenderer;
begin
  RegisterOpenGLContext;
end;

begin
  StartChecks;
  RunFixture(TOpenGLTests);
end.
