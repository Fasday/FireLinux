program CanvasCheck;

{ FireLinux canvas check: one form that draws what FMX's canvases must agree on (gradients and opacity, dashes and
  caps, bitmap brushes, scaled and partial bitmaps, the PNG codec, text beyond the BMP, wrapping, alignment,
  trimming, styles, rotation, text as a path, a degenerate matrix), to compare the Skia raster canvas with FMX's
  cairo canvas (define NOSKIA). Run tests\run.ps1 -Skia to exercise the Skia path.

  Command line:
    --quit-after=N   closes the form after N seconds (default 2; 0 for manual inspection) }

uses
  System.StartUpCopy,
  FMX.Forms,
  FMX.Types,
  FMX.Graphics,
  CheckSupport, CheckRunner, DUnitX.TestFramework,
{$IFNDEF NOSKIA}
  FMX.Skia,
{$ENDIF}
  CanvasCheckMain in 'CanvasCheckMain.pas';

type
  [TestFixture]
  TCanvasTests = class
  public
    [Test]
    procedure PaintAndMeasure;
  end;

procedure TCanvasTests.PaintAndMeasure;
begin
  {$IFNDEF NOSKIA}
  Assert.AreEqual('TSkRasterCanvas', TCanvasManager.DefaultCanvas.ClassName);
  {$ELSE}
  Assert.AreEqual('TLinuxCanvas', TCanvasManager.DefaultCanvas.ClassName);
  {$ENDIF}
  Application.CreateForm(TCheckForm, CheckForm);
  Application.Run;
  Assert.IsTrue(TCheckForm.Painted, 'Expected a complete frame before closing');
  if TCheckForm.AutoClose then
    Assert.IsTrue(TCheckForm.TimerClosed, 'The quit timer did not close the form');
end;

begin
{$IFNDEF NOSKIA}
  GlobalUseSkia := True;
{$ENDIF}
  StartChecks;
  RunFixture(TCanvasTests);
end.
