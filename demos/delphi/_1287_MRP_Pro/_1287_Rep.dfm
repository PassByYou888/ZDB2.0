object Rep_Form: TRep_Form
  Left = 0
  Top = 0
  Caption = #25253#34920#20013#24515
  ClientHeight = 700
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
      Caption = #25253#34920#20013#24515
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
      Caption = #29992#36884#65306#35746#21333#36827#24230#12289#40784#22871#32570#26009#12289#24037#26102#36798#25104#12289#25104#26412#26126#32454#12289#20135#33021#36127#33655#20116#24352#34920#65292#22343#25353#26368#26032#21333#25454#23454#26102#35745#31639#12290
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
    Top = 624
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
      Width = 120
      Height = 34
      Caption = #21047#26032#25253#34920
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 0
      OnClick = btnRefreshClick
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 670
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
  object pcRep: TPageControl
    Left = 0
    Top = 64
    Width = 1100
    Height = 560
    ActivePage = tsProgress
    Align = alClient
    TabOrder = 3
    object tsProgress: TTabSheet
      Caption = #35746#21333#36827#24230
      object sgProgress: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 526
        Align = alClient
        ColCount = 7
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          120
          220
          80
          80
          70
          60
          100)
      end
    end
    object tsKit: TTabSheet
      Caption = #40784#22871#20998#26512
      object sgKit: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 526
        Align = alClient
        ColCount = 5
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          120
          260
          90
          110
          80)
      end
    end
    object tsHours: TTabSheet
      Caption = #24037#26102#32479#35745
      object sgHours: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 526
        Align = alClient
        ColCount = 6
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          90
          180
          100
          100
          100
          90)
      end
    end
    object tsCost: TTabSheet
      Caption = #25104#26412#26126#32454
      object sgCost: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 526
        Align = alClient
        ColCount = 7
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          120
          220
          80
          100
          100
          100
          100)
      end
    end
    object tsLoad: TTabSheet
      Caption = #20135#33021#36127#33655
      object sgLoad: TStringGrid
        Left = 0
        Top = 0
        Width = 1092
        Height = 526
        Align = alClient
        ColCount = 6
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          90
          180
          90
          100
          100
          80)
      end
    end
  end
end
