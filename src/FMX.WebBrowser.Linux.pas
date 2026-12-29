{ Keep browser controls streamable without creating a foreign GTK window. }
unit FMX.WebBrowser.Linux;

interface

type
  IWebKit2GTK = interface(IInterface)
    ['{67453848-9C41-440C-8AE3-5D0E2E8F156C}']
    function GetWebView: Pointer;
  end;

procedure RegisterWebBrowserService;
procedure UnRegisterWebBrowserService;

implementation

uses
  System.SysUtils, FMX.Types, FMX.Graphics, FMX.WebBrowser, FMX.Platform, FireLinux.Log;

type
  TBrowserFactory = class(TWBFactoryService)
  protected
    function DoCreateWebBrowser: ICustomBrowser; override;
  end;

  TUnavailableBrowser = class(TInterfacedObject, ICustomBrowser, IWebKit2GTK)
  private
    [Weak] FControl: TCustomWebBrowser;
    FAddress: string;
    FCaching, FVisible: Boolean;
    function Unavailable: Boolean;
    procedure Ignore;
    function ICustomBrowser.GetCanGoBack = Unavailable;
    function ICustomBrowser.GetCanGoForward = Unavailable;
    procedure ICustomBrowser.Reload = Ignore;
    procedure ICustomBrowser.Stop = Ignore;
    procedure ICustomBrowser.GoBack = Ignore;
    procedure ICustomBrowser.GoForward = Ignore;
    procedure ICustomBrowser.GoHome = Ignore;
    procedure ICustomBrowser.UpdateContentFromControl = Ignore;
  public
    function GetWebView: Pointer;
    function CaptureBitmap: TBitmap;
    function GetURL: string;
    procedure SetURL(const Value: string);
    function GetEnableCaching: Boolean;
    procedure SetEnableCaching(const Value: Boolean);
    procedure SetWebBrowserControl(const Value: TCustomWebBrowser);
    function GetParent: TFmxObject;
    function GetVisible: Boolean;
    procedure Show;
    procedure Hide;
    procedure Navigate;
    procedure EvaluateJavaScript(const Code: string);
    procedure LoadFromStrings(const Content, Base: string); overload;
    procedure LoadFromStrings(const Content: string; const Encoding: TEncoding; const Base: string); overload;
  end;

  TBrowserAccess = class(TCustomWebBrowser);

function TBrowserFactory.DoCreateWebBrowser: ICustomBrowser;
begin
  WlLogOnce('webview-placeholder', 'Embedded web content is unavailable.');
  Result := TUnavailableBrowser.Create;
end;

function TUnavailableBrowser.Unavailable: Boolean;
begin
  Result := False;
end;

procedure TUnavailableBrowser.Ignore;
begin
end;

function TUnavailableBrowser.GetWebView: Pointer;
begin
  Result := nil;
end;

function TUnavailableBrowser.CaptureBitmap: TBitmap;
begin
  Result := nil;
end;

function TUnavailableBrowser.GetURL: string;
begin
  Result := FAddress;
end;

procedure TUnavailableBrowser.SetURL(const Value: string);
begin
  FAddress := Value;
end;

function TUnavailableBrowser.GetEnableCaching: Boolean;
begin
  Result := FCaching;
end;

procedure TUnavailableBrowser.SetEnableCaching(const Value: Boolean);
begin
  FCaching := Value;
end;

procedure TUnavailableBrowser.SetWebBrowserControl(const Value: TCustomWebBrowser);
begin
  FControl := Value;
end;

function TUnavailableBrowser.GetParent: TFmxObject;
begin
  if FControl <> nil then
    Exit(FControl.Parent);
  Result := nil;
end;

function TUnavailableBrowser.GetVisible: Boolean;
begin
  Result := FVisible;
end;

procedure TUnavailableBrowser.Show;
begin
  FVisible := True;
end;

procedure TUnavailableBrowser.Hide;
begin
  FVisible := False;
end;

procedure TUnavailableBrowser.Navigate;
begin
  var Cancel := False;
  if FControl <> nil then
    TBrowserAccess(FControl).ShouldStartLoading(FAddress, Cancel);
end;

procedure TUnavailableBrowser.EvaluateJavaScript(const Code: string);
begin
  WlLogOnce('browser-js', 'JavaScript requires a browser engine.');
end;

procedure TUnavailableBrowser.LoadFromStrings(const Content, Base: string);
begin
  SetURL(Base);
end;

procedure TUnavailableBrowser.LoadFromStrings(const Content: string; const Encoding: TEncoding; const Base: string);
begin
  SetURL(Base);
end;

procedure RegisterWebBrowserService;
begin
  TPlatformServices.Current.AddPlatformService(IFMXWBService, TBrowserFactory.Create);
end;

procedure UnRegisterWebBrowserService;
begin
  TPlatformServices.Current.RemovePlatformService(IFMXWBService);
end;

end.
