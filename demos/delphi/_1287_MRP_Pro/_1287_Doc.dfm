object Doc_Form: TDoc_Form
  Left = 0
  Top = 0
  Caption = #21333#25454#20013#24515
  ClientHeight = 680
  ClientWidth = 1100
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1100
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 8
      Width = 140
      Height = 28
      Caption = #21333#25454#20013#24515
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -20
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblHint: TLabel
      Left = 16
      Top = 40
      Width = 1060
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#26597#35810#24050#36807#36134#30340#39046#26009' / '#25253#24037' / '#20837#24211#21333#25454#19982#24211#23384#21488#36134#65292#24182#21487#23548#20986' CSV'#12290#21333#25454#19981#21487#20462#25913#65292#21482#33021#26032#22686#20914#27491#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlBar: TPanel
    Left = 0
    Top = 604
    Width = 1100
    Height = 46
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object btnRefresh: TButton
      Left = 12
      Top = 6
      Width = 110
      Height = 34
      Caption = #21047#26032
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 0
      OnClick = btnRefreshClick
    end
    object btnStock: TButton
      Left = 132
      Top = 6
      Width = 130
      Height = 34
      Caption = #23548#20986#24211#23384' CSV'
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = btnStockClick
    end
    object btnLedger: TButton
      Left = 272
      Top = 6
      Width = 130
      Height = 34
      Caption = #23548#20986#21488#36134' CSV'
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = btnLedgerClick
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 650
    Width = 1100
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 1100
      Height = 30
      Align = alClient
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 5
      Margins.Right = 12
      Margins.Bottom = 5
      AutoSize = False
      Caption = #23601#32490
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
  end
  object pcDoc: TPageControl
    Left = 0
    Top = 64
    Width = 1100
    Height = 540
    ActivePage = tsIssue
    Align = alClient
    TabOrder = 3
    object tsIssue: TTabSheet
      Caption = #39046#26009#21333
      object sgIssue: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 506
        Align = alClient
        ColCount = 5
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          130
          100
          130
          70
          110)
      end
    end
    object tsReport: TTabSheet
      Caption = #25253#24037#21333
      object sgReport: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 506
        Align = alClient
        ColCount = 8
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          130
          100
          130
          60
          70
          70
          80
          100)
      end
    end
    object tsReceipt: TTabSheet
      Caption = #23436#24037#20837#24211#21333
      object sgReceipt: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 506
        Align = alClient
        ColCount = 7
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          130
          100
          130
          80
          100
          100
          100)
      end
    end
    object tsLedger: TTabSheet
      Caption = #24211#23384#21488#36134
      object sgLedger: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 506
        Align = alClient
        ColCount = 9
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          100
          120
          80
          160
          60
          70
          70
          70
          90)
      end
    end
  end
end
