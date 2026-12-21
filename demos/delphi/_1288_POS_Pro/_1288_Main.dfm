object Main_Form: TMain_Form
  Left = 0
  Top = 0
  Caption = #36229#24066#38646#21806#31649#29702#31995#32479
  ClientHeight = 720
  ClientWidth = 1180
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnActivate = FormActivate
  OnShow = FormShow
  TextHeight = 17
  object pnlSide: TPanel
    Left = 0
    Top = 0
    Width = 220
    Height = 720
    Align = alLeft
    BevelOuter = bvNone
    Color = 3815994
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblBrand: TLabel
      Left = 20
      Top = 18
      Width = 120
      Height = 27
      Caption = #36229#24066#38646#21806
      Font.Charset = GB2312_CHARSET
      Font.Color = clWhite
      Font.Height = -21
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblBrandSub: TLabel
      Left = 22
      Top = 56
      Width = 180
      Height = 17
      Caption = #25910#38134' '#183' '#36135#26550' '#183' '#20250#21592' '#183' '#25253#34920
      Font.Charset = GB2312_CHARSET
      Font.Color = 12632256
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblSec1: TLabel
      Left = 22
      Top = 96
      Width = 100
      Height = 17
      Caption = #25910#38134#19982#21334#22330
      Font.Charset = GB2312_CHARSET
      Font.Color = 12632256
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblSec2: TLabel
      Left = 22
      Top = 292
      Width = 60
      Height = 17
      Caption = #26723#26696
      Font.Charset = GB2312_CHARSET
      Font.Color = 12632256
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblSec3: TLabel
      Left = 22
      Top = 420
      Width = 60
      Height = 17
      Caption = #24211#23384#19994#21153
      Font.Charset = GB2312_CHARSET
      Font.Color = 12632256
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblSec4: TLabel
      Left = 22
      Top = 582
      Width = 100
      Height = 17
      Caption = #21333#25454#19982#25253#34920
      Font.Charset = GB2312_CHARSET
      Font.Color = 12632256
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object btnPos: TButton
      Left = 14
      Top = 118
      Width = 192
      Height = 30
      Caption = #25910#38134#21488
      TabOrder = 0
      OnClick = btnPosClick
    end
    object btnShelf: TButton
      Left = 14
      Top = 152
      Width = 192
      Height = 30
      Caption = #36135#26550#19982#38472#21015
      TabOrder = 1
      OnClick = btnShelfClick
    end
    object btnMember: TButton
      Left = 14
      Top = 186
      Width = 192
      Height = 30
      Caption = #20250#21592
      TabOrder = 2
      OnClick = btnMemberClick
    end
    object btnPromo: TButton
      Left = 14
      Top = 220
      Width = 192
      Height = 30
      Caption = #20419#38144
      TabOrder = 3
      OnClick = btnPromoClick
    end
    object btnShift: TButton
      Left = 14
      Top = 254
      Width = 192
      Height = 30
      Caption = #20132#29677#23545#36134
      TabOrder = 4
      OnClick = btnShiftClick
    end
    object btnItem: TButton
      Left = 14
      Top = 314
      Width = 192
      Height = 30
      Caption = #21830#21697#26723#26696
      TabOrder = 5
      OnClick = btnItemClick
    end
    object btnWh: TButton
      Left = 14
      Top = 348
      Width = 192
      Height = 30
      Caption = #38376#24215#19982#20179#24211
      TabOrder = 6
      OnClick = btnWhClick
    end
    object btnPartner: TButton
      Left = 14
      Top = 382
      Width = 192
      Height = 30
      Caption = #20379#24212#21830'/'#23458#25143
      TabOrder = 7
      OnClick = btnPartnerClick
    end
    object btnIn: TButton
      Left = 14
      Top = 442
      Width = 192
      Height = 30
      Caption = #37319#36141#20837#24211
      TabOrder = 8
      OnClick = btnInClick
    end
    object btnOut: TButton
      Left = 14
      Top = 476
      Width = 192
      Height = 30
      Caption = #38144#21806#20986#24211#65288#25163#24037#65289
      TabOrder = 9
      OnClick = btnOutClick
    end
    object btnMove: TButton
      Left = 14
      Top = 510
      Width = 192
      Height = 30
      Caption = #35843#25320
      TabOrder = 10
      OnClick = btnMoveClick
    end
    object btnAdjust: TButton
      Left = 14
      Top = 544
      Width = 192
      Height = 30
      Caption = #30424#28857
      TabOrder = 11
      OnClick = btnAdjustClick
    end
    object btnDoc: TButton
      Left = 14
      Top = 604
      Width = 192
      Height = 30
      Caption = #21333#25454#20013#24515
      TabOrder = 12
      OnClick = btnDocClick
    end
    object btnRep: TButton
      Left = 14
      Top = 638
      Width = 192
      Height = 30
      Caption = #25253#34920
      TabOrder = 13
      OnClick = btnRepClick
    end
    object btnSettle: TButton
      Left = 14
      Top = 672
      Width = 192
      Height = 30
      Caption = #25910#20184#27454
      TabOrder = 14
      OnClick = btnSettleClick
    end
  end
  object pnlWork: TPanel
    Left = 220
    Top = 0
    Width = 960
    Height = 720
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object pnlKpi: TPanel
      Left = 0
      Top = 0
      Width = 960
      Height = 110
      Align = alTop
      BevelOuter = bvNone
      Color = 15921906
      ParentBackground = False
      ParentColor = False
      TabOrder = 0
      object pnlK1: TPanel
        Left = 16
        Top = 16
        Width = 164
        Height = 76
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        ParentColor = False
        TabOrder = 0
        object lblK1Cap: TLabel
          Left = 12
          Top = 8
          Width = 70
          Height = 17
          Caption = #20170#26085#20928#38144#21806
          Font.Charset = GB2312_CHARSET
          Font.Color = 8421504
          Font.Height = -12
          Font.Name = #24494#36719#38597#40657
          Font.Style = []
          ParentFont = False
        end
        object lblK1Val: TLabel
          Left = 12
          Top = 32
          Width = 140
          Height = 32
          AutoSize = False
          Caption = '0.00'
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -21
          Font.Name = #24494#36719#38597#40657
          Font.Style = [fsBold]
          ParentFont = False
        end
      end
      object pnlK2: TPanel
        Left = 188
        Top = 16
        Width = 164
        Height = 76
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        ParentColor = False
        TabOrder = 1
        object lblK2Cap: TLabel
          Left = 12
          Top = 8
          Width = 70
          Height = 17
          Caption = #20170#26085#21333#25968
          Font.Charset = GB2312_CHARSET
          Font.Color = 8421504
          Font.Height = -12
          Font.Name = #24494#36719#38597#40657
          Font.Style = []
          ParentFont = False
        end
        object lblK2Val: TLabel
          Left = 12
          Top = 32
          Width = 140
          Height = 32
          AutoSize = False
          Caption = '0 '#21333
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -21
          Font.Name = #24494#36719#38597#40657
          Font.Style = [fsBold]
          ParentFont = False
        end
      end
      object pnlK3: TPanel
        Left = 360
        Top = 16
        Width = 164
        Height = 76
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        ParentColor = False
        TabOrder = 2
        object lblK3Cap: TLabel
          Left = 12
          Top = 8
          Width = 70
          Height = 17
          Caption = #23458#21333#20215
          Font.Charset = GB2312_CHARSET
          Font.Color = 8421504
          Font.Height = -12
          Font.Name = #24494#36719#38597#40657
          Font.Style = []
          ParentFont = False
        end
        object lblK3Val: TLabel
          Left = 12
          Top = 32
          Width = 140
          Height = 32
          AutoSize = False
          Caption = '0.00'
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -21
          Font.Name = #24494#36719#38597#40657
          Font.Style = [fsBold]
          ParentFont = False
        end
      end
      object pnlK4: TPanel
        Left = 532
        Top = 16
        Width = 164
        Height = 76
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        ParentColor = False
        TabOrder = 3
        object lblK4Cap: TLabel
          Left = 12
          Top = 8
          Width = 80
          Height = 17
          Caption = #24211#23384#37329#39069
          Font.Charset = GB2312_CHARSET
          Font.Color = 8421504
          Font.Height = -12
          Font.Name = #24494#36719#38597#40657
          Font.Style = []
          ParentFont = False
        end
        object lblK4Val: TLabel
          Left = 12
          Top = 32
          Width = 140
          Height = 32
          AutoSize = False
          Caption = '0.00'
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -21
          Font.Name = #24494#36719#38597#40657
          Font.Style = [fsBold]
          ParentFont = False
        end
      end
      object pnlK5: TPanel
        Left = 704
        Top = 16
        Width = 164
        Height = 76
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        ParentColor = False
        TabOrder = 4
        object lblK5Cap: TLabel
          Left = 12
          Top = 8
          Width = 90
          Height = 17
          Caption = #38656#34917#36135#20301
          Font.Charset = GB2312_CHARSET
          Font.Color = 8421504
          Font.Height = -12
          Font.Name = #24494#36719#38597#40657
          Font.Style = []
          ParentFont = False
        end
        object lblK5Val: TLabel
          Left = 12
          Top = 32
          Width = 140
          Height = 32
          AutoSize = False
          Caption = '0 '#20010#36135#20301
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -21
          Font.Name = #24494#36719#38597#40657
          Font.Style = [fsBold]
          ParentFont = False
        end
      end
      object btnRefresh: TButton
        Left = 876
        Top = 36
        Width = 72
        Height = 36
        Caption = #21047#26032
        TabOrder = 5
        OnClick = btnRefreshClick
      end
      object btnSeed: TButton
        Left = 876
        Top = 76
        Width = 72
        Height = 32
        Caption = #28436#31034#25968#25454
        TabOrder = 6
        OnClick = btnSeedClick
      end
    end
    object pnlBottom: TPanel
      Left = 0
      Top = 110
      Width = 960
      Height = 610
      Align = alClient
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      ParentColor = False
      TabOrder = 1
      object lblStatus: TLabel
        Left = 0
        Top = 580
        Width = 960
        Height = 30
        Align = alBottom
        AutoSize = False
        Caption = '  '#23601#32490
        Color = 16448250
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentColor = False
        ParentFont = False
        Layout = tlCenter
        WordWrap = False
      end
      object pnlLow: TPanel
        Left = 0
        Top = 0
        Width = 960
        Height = 580
        Align = alClient
        BevelOuter = bvNone
        Color = clWhite
        ParentBackground = False
        ParentColor = False
        TabOrder = 0
        object lblLowCap: TLabel
          Left = 16
          Top = 8
          Width = 300
          Height = 18
          Caption = #34917#36135#28165#21333
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -13
          Font.Name = #24494#36719#38597#40657
          Font.Style = [fsBold]
          ParentFont = False
        end
        object lblRecentCap: TLabel
          Left = 16
          Top = 290
          Width = 300
          Height = 18
          Caption = #26368#36817#21333#25454
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -13
          Font.Name = #24494#36719#38597#40657
          Font.Style = [fsBold]
          ParentFont = False
        end
        object sgLow: TStringGrid
          Left = 16
          Top = 32
          Width = 928
          Height = 248
          Anchors = [akLeft, akTop, akRight]
          ColCount = 5
          DefaultRowHeight = 22
          FixedCols = 0
          RowCount = 2
          Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
          TabOrder = 0
          ColWidths = (
            100
            340
            110
            110
            140)
        end
        object sgRecent: TStringGrid
          Left = 16
          Top = 314
          Width = 928
          Height = 250
          Anchors = [akLeft, akTop, akRight, akBottom]
          ColCount = 5
          DefaultRowHeight = 22
          FixedCols = 0
          RowCount = 2
          Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
          TabOrder = 1
          ColWidths = (
            160
            120
            200
            120
            140)
        end
      end
    end
  end
end
