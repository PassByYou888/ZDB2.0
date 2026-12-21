object Partner_Form: TPartner_Form
  Left = 0
  Top = 0
  Caption = #24448#26469#21333#20301
  ClientHeight = 620
  ClientWidth = 1000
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
    Width = 1000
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
      Width = 140
      Height = 24
      Caption = #24448#26469#21333#20301
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 170
      Top = 20
      Width = 60
      Height = 17
      Caption = #26597#25214
    end
    object edSearch: TEdit
      Left = 216
      Top = 14
      Width = 190
      Height = 25
      TabOrder = 0
      OnChange = edSearchChange
    end
    object btnNew: TButton
      Left = 620
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #26032#22686
      TabOrder = 1
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 716
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20445#23384
      TabOrder = 2
      OnClick = btnSaveClick
    end
    object btnClose: TButton
      Left = 812
      Top = 12
      Width = 90
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 3
      OnClick = btnCloseClick
    end
  end
  object pnlEdit: TPanel
    Left = 660
    Top = 56
    Width = 340
    Height = 564
    Align = alRight
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblCode: TLabel
      Left = 16
      Top = 12
      Width = 60
      Height = 17
      Caption = #21333#20301#32534#30721
    end
    object lblKind: TLabel
      Left = 176
      Top = 12
      Width = 60
      Height = 17
      Caption = #21333#20301#31867#22411
    end
    object lblName: TLabel
      Left = 16
      Top = 76
      Width = 60
      Height = 17
      Caption = #21333#20301#21517#31216
    end
    object lblContact: TLabel
      Left = 16
      Top = 140
      Width = 60
      Height = 17
      Caption = #32852#31995#20154
    end
    object lblPhone: TLabel
      Left = 16
      Top = 204
      Width = 60
      Height = 17
      Caption = #32852#31995#30005#35805
    end
    object lblAddr: TLabel
      Left = 16
      Top = 268
      Width = 60
      Height = 17
      Caption = #22320#22336
    end
    object lblBalance: TLabel
      Left = 16
      Top = 340
      Width = 300
      Height = 22
      Caption = #20313#39069#65306'0.00'
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -15
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblStatus: TLabel
      Left = 16
      Top = 380
      Width = 306
      Height = 80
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
    object edCode: TEdit
      Left = 16
      Top = 36
      Width = 140
      Height = 25
      TabOrder = 0
    end
    object cbKind: TComboBox
      Left = 176
      Top = 36
      Width = 140
      Height = 25
      Style = csDropDownList
      TabOrder = 1
    end
    object edName: TEdit
      Left = 16
      Top = 100
      Width = 300
      Height = 25
      TabOrder = 2
    end
    object edContact: TEdit
      Left = 16
      Top = 164
      Width = 300
      Height = 25
      TabOrder = 3
    end
    object edPhone: TEdit
      Left = 16
      Top = 228
      Width = 300
      Height = 25
      TabOrder = 4
    end
    object edAddr: TEdit
      Left = 16
      Top = 292
      Width = 300
      Height = 25
      TabOrder = 5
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
        60
        60
        170
        80
        110
        80
        80)
    end
  end
end
