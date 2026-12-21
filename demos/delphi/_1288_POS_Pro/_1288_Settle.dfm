object Settle_Form: TSettle_Form
  Left = 0
  Top = 0
  Caption = #25910#20184#27454#30331#35760
  ClientHeight = 620
  ClientWidth = 980
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 980
    Height = 56
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 14
      Width = 120
      Height = 24
      Caption = #25910#20184#27454#30331#35760
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 150
      Top = 20
      Width = 560
      Height = 17
      Caption = #25910#27454#20914#24212#25910#12289#20184#27454#20914#24212#20184#65307#30331#35760#38169#20102#29992#12300#20316#24223#12301#65292#20313#39069#33258#21160#24674#22797#65292#35760#24405#30041#30165#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object btnVoid: TButton
      Left = 660
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20316#24223
      TabOrder = 0
      OnClick = btnVoidClick
    end
    object btnRefresh: TButton
      Left = 756
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #21047#26032
      TabOrder = 1
      OnClick = btnRefreshClick
    end
    object btnClose: TButton
      Left = 852
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 2
      OnClick = btnCloseClick
    end
  end
  object pnlEdit: TPanel
    Left = 660
    Top = 56
    Width = 320
    Height = 564
    Align = alRight
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblPartner: TLabel
      Left = 16
      Top = 14
      Width = 60
      Height = 17
      Caption = #24448#26469#21333#20301
    end
    object lblKind: TLabel
      Left = 16
      Top = 76
      Width = 60
      Height = 17
      Caption = #25910#20184#26041#21521
    end
    object lblDay: TLabel
      Left = 176
      Top = 76
      Width = 40
      Height = 17
      Caption = #26085#26399
    end
    object lblAmount: TLabel
      Left = 16
      Top = 138
      Width = 60
      Height = 17
      Caption = #37329#39069#65288#20803#65289
    end
    object lblMemo: TLabel
      Left = 16
      Top = 200
      Width = 60
      Height = 17
      Caption = #25688#35201
    end
    object lblOpenCap: TLabel
      Left = 16
      Top = 268
      Width = 120
      Height = 17
      Caption = #35813#21333#20301#24403#21069#20313#39069
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblOpenVal: TLabel
      Left = 16
      Top = 290
      Width = 240
      Height = 26
      Caption = #8212
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblStatus: TLabel
      Left = 16
      Top = 400
      Width = 288
      Height = 110
      AutoSize = False
      Caption = #25552#31034
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object cbPartner: TComboBox
      Left = 16
      Top = 36
      Width = 288
      Height = 25
      Style = csDropDownList
      TabOrder = 0
      OnChange = cbPartnerChange
    end
    object cbKind: TComboBox
      Left = 16
      Top = 98
      Width = 148
      Height = 25
      Style = csDropDownList
      TabOrder = 1
      OnChange = cbKindChange
    end
    object edDay: TEdit
      Left = 176
      Top = 98
      Width = 128
      Height = 25
      TabOrder = 2
    end
    object edAmount: TEdit
      Left = 16
      Top = 160
      Width = 288
      Height = 25
      TabOrder = 3
    end
    object edMemo: TEdit
      Left = 16
      Top = 222
      Width = 288
      Height = 25
      TabOrder = 4
    end
    object btnPost: TButton
      Left = 16
      Top = 338
      Width = 288
      Height = 38
      Caption = #30331#35760#36825#31508#25910#20184#27454
      Default = True
      TabOrder = 5
      OnClick = btnPostClick
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 56
    Width = 660
    Height = 564
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object sg: TStringGrid
      Left = 0
      Top = 0
      Width = 660
      Height = 564
      Align = alClient
      ColCount = 7
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgSelectCell
      ColWidths = (
        84
        120
        56
        140
        86
        110
        58)
    end
  end
end
