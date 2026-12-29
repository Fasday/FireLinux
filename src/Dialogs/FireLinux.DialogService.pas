unit FireLinux.DialogService;

interface

procedure RegisterDialogService;

implementation

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, FMX.Dialogs,
  FMX.Platform, FMX.Printer, FMX.DialogHelper, FireLinux.Dialogs, FireLinux.DialogTypes,
  FireLinux.Fmux, FireLinux.Printing;

type
  TDialogService = class(TInterfacedObject, IFMXDialogService)
  private
    function Choose(const Dialog: TOpenDialog; Files: TStrings; Kind: TFireLinuxFileDialogKind): Boolean;
  public
    function DialogOpenFiles(const Dialog: TOpenDialog; var Files: TStrings; Mode: TDialogType): Boolean;
    function DialogSaveFiles(const Dialog: TOpenDialog; var Files: TStrings): Boolean;
    function DialogPrint(var Collate, ToFile: Boolean; var First, Last, Copies: Integer; MinPage, MaxPage: Integer;
      var Range: TPrintRange; Options: TPrintDialogOptions): Boolean;
    function DialogPrinterSetup: Boolean;
    function PageSetupGetDefaults(var Margin, Minimum: TRect; var Size: TPointF; Units: TPageMeasureUnits;
      Options: TPageSetupDialogOptions): Boolean;
    function DialogPageSetup(var Margin, Minimum: TRect; var Size: TPointF; var Units: TPageMeasureUnits;
      Options: TPageSetupDialogOptions): Boolean;
    function MessageDialog(const Text: string; const Kind: TMsgDlgType; const Buttons: TMsgDlgButtons;
      const Default: TMsgDlgBtn; const X, Y: Integer; const Help: THelpContext; const HelpFile: string): Integer; overload;
    procedure MessageDialog(const Text: string; const Kind: TMsgDlgType; const Buttons: TMsgDlgButtons;
      const Default: TMsgDlgBtn; const X, Y: Integer; const Help: THelpContext; const HelpFile: string;
      const Done: TInputCloseDialogProc); overload;
    function InputQuery(const Caption: string; const Prompts: array of string; var Values: array of string;
      const Accept: TInputCloseQueryFunc): Boolean; overload;
    procedure InputQuery(const Caption: string; const Prompts, Values: array of string;
      const Done: TInputCloseQueryProc); overload;
  end;

function TDialogService.Choose(const Dialog: TOpenDialog; Files: TStrings; Kind: TFireLinuxFileDialogKind): Boolean;
var
  Request: TFireLinuxFileDialogRequest;
  Paths: TArray<string>;
begin
  MessageDialogCheckInUIThread;
  Request.Kind := Kind;
  Request.Title := Dialog.Title;
  Request.InitialFile := Dialog.FileName;
  Request.InitialFolder := Dialog.InitialDir;
  Request.FilterIndex := Dialog.FilterIndex;
  Request.Filters := ParseFilter(Dialog.Filter);
  Request.Multiple := (Kind = TFireLinuxFileDialogKind.OpenFile) and (TOpenOption.ofAllowMultiSelect in Dialog.Options);
  Request.ConfirmOverwrite := TOpenOption.ofOverwritePrompt in Dialog.Options;
  Files.Clear;
  var Selected := Request.FilterIndex;
  Result := GetFireLinuxDialogBackend.FileDialog(Request, Paths, Selected);
  if not Result then
    Exit;
  if (Length(Paths) = 0) or (not Request.Multiple and (Length(Paths) <> 1)) then
    raise EArgumentException.Create('The file dialog returned an invalid selection');
  for var Path in Paths do
    if (Path = '') or Path.Contains(#0) then
      raise EArgumentException.Create('Invalid filename returned by dialog backend');
  Files.AddStrings(Paths);
  Dialog.FileName := Paths[0];
  Dialog.FilterIndex := Selected;
end;

function TDialogService.DialogOpenFiles(const Dialog: TOpenDialog; var Files: TStrings; Mode: TDialogType): Boolean;
begin
  if Mode = TDialogType.Directory then
    Exit(Choose(Dialog, Files, TFireLinuxFileDialogKind.SelectFolder));
  Result := Choose(Dialog, Files, TFireLinuxFileDialogKind.OpenFile);
end;

function TDialogService.DialogSaveFiles(const Dialog: TOpenDialog; var Files: TStrings): Boolean;
begin
  Result := Choose(Dialog, Files, TFireLinuxFileDialogKind.SaveFile);
end;

function TDialogService.DialogPrint(var Collate, ToFile: Boolean; var First, Last, Copies: Integer;
  MinPage, MaxPage: Integer; var Range: TPrintRange; Options: TPrintDialogOptions): Boolean;
begin
  var Index := 0;
  for var I := 0 to Printer.Count - 1 do
    if Printer.Printers[I] = Printer.ActivePrinter then
      Index := I;
  var Flags := 0;
  for var Option in Options do
    Flags := Flags or (1 shl Ord(Option));
  Result := PrintDialog(Collate, ToFile, First, Last, Copies, MinPage, MaxPage, Range, Flags, Index);
  if Result and (Index >= 0) and (Index < Printer.Count) then
    Printer.ActivePrinter := Printer.Printers[Index];
end;

function TDialogService.DialogPrinterSetup: Boolean;
begin
  var Dialog := TPrintDialog.Create(nil);
  try
    Result := Dialog.Execute;
  finally
    Dialog.Free;
  end;
end;

function TDialogService.PageSetupGetDefaults(var Margin, Minimum: TRect; var Size: TPointF; Units: TPageMeasureUnits;
  Options: TPageSetupDialogOptions): Boolean;
begin
  Result := PageDefaults(Margin, Minimum, Size, Units, 0);
end;

function TDialogService.DialogPageSetup(var Margin, Minimum: TRect; var Size: TPointF; var Units: TPageMeasureUnits;
  Options: TPageSetupDialogOptions): Boolean;
begin
  Result := PageSetup(Margin, Minimum, Size, Units, 0);
end;

function TDialogService.MessageDialog(const Text: string; const Kind: TMsgDlgType; const Buttons: TMsgDlgButtons;
  const Default: TMsgDlgBtn; const X, Y: Integer; const Help: THelpContext; const HelpFile: string): Integer;
begin
  Result := GetFireLinuxDialogBackend.MessageDialog(Text, Kind, Buttons, Default);
end;

procedure TDialogService.MessageDialog(const Text: string; const Kind: TMsgDlgType; const Buttons: TMsgDlgButtons;
  const Default: TMsgDlgBtn; const X, Y: Integer; const Help: THelpContext; const HelpFile: string;
  const Done: TInputCloseDialogProc);
begin
  var Service := TPlatformServices.Current.GetPlatformService(IFMXDialogServiceAsync) as IFMXDialogServiceAsync;
  Service.MessageDialogAsync(Text, Kind, Buttons, Default, Help, Done);
end;

function TDialogService.InputQuery(const Caption: string; const Prompts: array of string; var Values: array of string;
  const Accept: TInputCloseQueryFunc): Boolean;
begin
  var Service := TPlatformServices.Current.GetPlatformService(IFMXDialogServiceSync) as IFMXDialogServiceSync;
  repeat
    Result := Service.InputQuerySync(Caption, Prompts, Values);
  until not Result or not Assigned(Accept) or Accept(Values);
end;

procedure TDialogService.InputQuery(const Caption: string; const Prompts, Values: array of string;
  const Done: TInputCloseQueryProc);
begin
  var Service := TPlatformServices.Current.GetPlatformService(IFMXDialogServiceAsync) as IFMXDialogServiceAsync;
  Service.InputQueryAsync(Caption, Prompts, Values, Done);
end;

procedure RegisterDialogService;
begin
  TPlatformServices.Current.AddPlatformService(IFMXDialogService, TDialogService.Create);
  RegisterMessageServices;
end;

end.
