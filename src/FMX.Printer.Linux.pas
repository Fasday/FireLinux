unit FMX.Printer.Linux;

interface

uses FMX.Printer;

type
  TPaperSize = record
    Name: string;
    Width, Height: Double;
  end;
  TPaperSizes = TArray<TPaperSize>;

  TLinuxPrinterDevice = class(TPrinterDevice)
  private
    FHandle: Pointer;
    function ListPaper(Printable: Boolean): TPaperSizes;
    function FullSizes: TPaperSizes;
    function PrintableSizes: TPaperSizes;
    procedure AskEveryTime(const Value: Boolean);
  protected
    procedure RefreshDPIList; override;
    procedure ActiveDPIChanged; override;
    function GetTitle: string; override;
  public
    constructor Create(Handle: Pointer; const Name: string);
    procedure AddCustomPaperSize(Name: PChar; Width, Height: Double);
    function SelectFormatByPaperSize(Width, Height: Double): Integer;
    property LinuxPrinter: Pointer read FHandle;
    property PaperSizes: TPaperSizes read FullSizes;
    property PaperSizesWithMargins: TPaperSizes read PrintableSizes;
    property AlwaysAskOutputFile: Boolean write AskEveryTime;
  end;

function ActualPrinterClass: TPrinterClass;

implementation

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, FMX.Graphics,
  FireLinux.Printing, FireLinux.FontManager;

type
  TDesktopPrinter = class(TPrinter)
  private
    FContext, FDevice: Pointer;
  protected
    procedure ActivePrinterChanged; override;
    procedure RefreshPrinterDevices; override;
    procedure SetDefaultPrinter; override;
    procedure RefreshFonts; override;
    function GetCapabilities: TPrinterCapabilities; override;
    function GetOrientation: TPrinterOrientation; override;
    procedure SetOrientation(Value: TPrinterOrientation); override;
    function GetNumCopies: Integer; override;
    procedure SetNumCopies(Value: Integer); override;
    function GetPageWidth: Integer; override;
    function GetPageHeight: Integer; override;
    function GetCanvas: TCanvas; override;
    procedure DoBeginDoc; override;
    procedure DoNewPage; override;
    procedure DoAbortDoc; override;
    procedure DoEndDoc; override;
  end;

function ActualPrinterClass: TPrinterClass;
begin
  Result := TDesktopPrinter;
end;

constructor TLinuxPrinterDevice.Create(Handle: Pointer; const Name: string);
begin
  inherited Create('Cairo', Name, '');
  FHandle := Handle;
end;

function TLinuxPrinterDevice.GetTitle: string;
begin
  Result := Device;
end;

procedure TLinuxPrinterDevice.RefreshDPIList;
begin
  FDPIList.Clear;
  FDPIList.Add(Point(PrinterDPI, PrinterDPI));
  FActiveDPIIndex := 0;
end;

procedure TLinuxPrinterDevice.ActiveDPIChanged;
begin
  // The PDF spooler accepts one logical resolution.
  FActiveDPIIndex := 0;
end;

procedure AddPaper(Context: Pointer; Paper: PChar; W, H: Double); cdecl;
var
  List: ^TPaperSizes;
begin
  List := Context;
  var Index := Length(List^);
  SetLength(List^, Index + 1);
  List^[Index].Name := Paper;
  List^[Index].Width := W;
  List^[Index].Height := H;
end;

function TLinuxPrinterDevice.ListPaper(Printable: Boolean): TPaperSizes;
begin
  Result := nil;
  EnumPaperSizes(FHandle, AddPaper, @Result, Printable);
end;

function TLinuxPrinterDevice.FullSizes: TPaperSizes;
begin
  Result := ListPaper(False);
end;

function TLinuxPrinterDevice.PrintableSizes: TPaperSizes;
begin
  Result := ListPaper(True);
end;

procedure TLinuxPrinterDevice.AddCustomPaperSize(Name: PChar; Width, Height: Double);
begin
  FireLinux.Printing.AddCustomPaperSize(Name, Width, Height);
end;

function TLinuxPrinterDevice.SelectFormatByPaperSize(Width, Height: Double): Integer;
begin
  Result := SelectFormat(FHandle, Width, Height);
end;

procedure TLinuxPrinterDevice.AskEveryTime(const Value: Boolean);
begin
  SetAlwaysAsk(Ord(Value));
end;

procedure AddPrinter(Context, Device: Pointer; Name: PChar); cdecl;
begin
  TDesktopPrinter(Context).FPrinters.Add(TLinuxPrinterDevice.Create(Device, Name));
end;

procedure TDesktopPrinter.RefreshPrinterDevices;
begin
  EnumPrinters(AddPrinter, Self);
end;

procedure TDesktopPrinter.SetDefaultPrinter;
begin
  FActivePrinter := 0;
  for var I := 0 to FPrinters.Count - 1 do
    if IsDefaultPrinter(TLinuxPrinterDevice(FPrinters[I]).LinuxPrinter) then
    begin
      FActivePrinter := I;
      Break;
    end;
end;

procedure TDesktopPrinter.ActivePrinterChanged;
begin
  FreeFonts;
end;

procedure TDesktopPrinter.RefreshFonts;
begin
  for var I := 0 to GetFontCount - 1 do
    FFonts.Add(GetFontName(I));
end;

function TDesktopPrinter.GetCapabilities: TPrinterCapabilities;
begin
  Result := [TPrinterCapability.pcOrientation, TPrinterCapability.pcCopies, TPrinterCapability.pcCollation];
end;

function TDesktopPrinter.GetOrientation: TPrinterOrientation;
begin
  Result := TPrinterOrientation(FireLinux.Printing.GetOrientation);
end;

procedure TDesktopPrinter.SetOrientation(Value: TPrinterOrientation);
begin
  CheckPrinting(False);
  FireLinux.Printing.SetOrientation(Ord(Value));
end;

function TDesktopPrinter.GetNumCopies: Integer;
begin
  Result := PrintCopies;
end;

procedure TDesktopPrinter.SetNumCopies(Value: Integer);
begin
  CheckPrinting(False);
  SetPrintCopies(Value);
end;

function TDesktopPrinter.GetPageWidth: Integer;
begin
  Result := PrintableSize.Width;
end;

function TDesktopPrinter.GetPageHeight: Integer;
begin
  Result := PrintableSize.Height;
end;

function TDesktopPrinter.GetCanvas: TCanvas;
begin
  if FCanvas = nil then
    FCanvas := TCanvasManager.CreateFromPrinter(Self);
  if not Printing then
    FCanvas.SetSize(PageWidth, PageHeight);
  Result := FCanvas;
end;

procedure TDesktopPrinter.DoBeginDoc;
begin
  FDevice := TLinuxPrinterDevice(ActivePrinter).LinuxPrinter;
  if not FireLinux.Printing.BeginDoc(FDevice, FContext) then
  begin
    if LastPrintError = '' then
      System.SysUtils.Abort;
    raise EPrinter.Create(LastPrintError);
  end;
  try
    if not GetCanvas.BeginScene(nil, THandle(FContext)) then
      raise EPrinter.Create('Cannot start the printer canvas');
  except
    FireLinux.Printing.AbortDoc(FDevice);
    FireLinux.Printing.EndDoc(FDevice);
    FContext := nil;
    raise;
  end;
end;

procedure TDesktopPrinter.DoNewPage;
begin
  if not BeginPage(FContext) then
    raise EPrinter.Create('Cannot start the next page');
end;

procedure TDesktopPrinter.DoAbortDoc;
begin
  FireLinux.Printing.AbortDoc(FDevice);
end;

procedure TDesktopPrinter.DoEndDoc;
begin
  try
    FCanvas.EndScene;
  finally
    FireLinux.Printing.EndDoc(FDevice);
    FContext := nil;
    FDevice := nil;
  end;
end;

end.
